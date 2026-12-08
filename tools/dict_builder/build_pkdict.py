#!/usr/bin/env python3
"""Offline binary dictionary compiler (`tools/dict_builder/build_pkdict.py`).

Compiles `unigrams.tsv` and `bigrams.tsv` into a 64-byte aligned, read-only,
mmap-ready `purekey.pkdict` binary image (16–20 MB) with:
  - PKDC Header (magic, version, 64B-aligned section offsets, header & body CRC32)
  - Aoe (1989) Double-Array Trie (`base[]`, `check[]`, `output[]` int32 arrays)
  - Posting Spans & Tagged Word Postings (8-bit KenLM quantized unigram weights)
  - Canonical Word Lexicon & Compact UTF-8 String Pool
  - Sorted Quantized Bigram Binary-Search Table (`prev_word_id`, `next_word_id`, `uint8_prob`)
"""

from __future__ import annotations
from array import array
import argparse
from collections import defaultdict, deque
import math
import pathlib
import time

from pkdict_format import (
    ALIGNMENT,
    BIGRAM_STRUCT,
    BI_QMAX,
    BI_QMIN,
    BIGRAM_BACKOFF_ID,
    BIGRAM_BOS_ID,
    BIGRAM_FLAG_BACKOFF,
    FREQ_SCALE,
    ENTRY_ABBR,
    ENTRY_APOSTROPHE,
    ENTRY_ENGLISH,
    ENTRY_PHRASE,
    ENTRY_SINGLE_CHAR,
    FLAG_ABBR_TOP25K,
    FLAG_MODELESS_ENGLISH,
    FLAG_QUANT8_BIGRAM,
    FLAG_TGHZ_8105_COMPLETE,
    HEADER_STRUCT,
    PKDICT_HEADER_SIZE,
    PKDICT_MAGIC,
    PKDICT_VERSION,
    POSTING_STRUCT,
    SPAN_STRUCT,
    UNI_QMAX,
    UNI_QMIN,
    WORD_STRUCT,
     char_to_code,
    compute_crc32,
    pad_to_64,
    quantize_u8,
)


class FastDoubleArrayTrieBuilder:
    """Zero-orphan Double-Array Trie builder using a free-slot doubly-linked list."""

    def __init__(self, initial_cap: int = 65536) -> None:
        self.cap = initial_cap
        self.base = array("i", [0] * initial_cap)
        self.check = array("i", [-1] * initial_cap)
        self.output = array("i", [-1] * initial_cap)

        # Sentinel 0 heads the free-slot doubly-linked list over slots >= 1
        self.next_free = array("i", [0] * initial_cap)
        self.prev_free = array("i", [0] * initial_cap)
        for i in range(initial_cap - 1):
            self.next_free[i] = i + 1
            self.prev_free[i + 1] = i
        self.next_free[initial_cap - 1] = -1
        self.prev_free[0] = -1

        self.check[0] = 0
        self.max_state = 0

    def _grow(self, min_cap: int) -> None:
        old_cap = self.cap
        new_cap = old_cap
        while new_cap <= min_cap:
            new_cap *= 2

        ext_len = new_cap - old_cap
        self.base.extend([0] * ext_len)
        self.check.extend([-1] * ext_len)
        self.output.extend([-1] * ext_len)
        self.next_free.extend([0] * ext_len)
        self.prev_free.extend([0] * ext_len)

        # Find tail of existing free list and splice new slots [old_cap .. new_cap - 1]
        tail = 0
        cur = self.next_free[0]
        while cur != -1:
            tail = cur
            cur = self.next_free[cur]

        self.next_free[tail] = old_cap
        self.prev_free[old_cap] = tail
        for i in range(old_cap, new_cap - 1):
            self.next_free[i] = i + 1
            self.prev_free[i + 1] = i
        self.next_free[new_cap - 1] = -1
        self.cap = new_cap

    def _alloc_slot(self, slot: int) -> None:
        p = self.prev_free[slot]
        n = self.next_free[slot]
        self.next_free[p] = n
        if n != -1:
            self.prev_free[n] = p
        if slot > self.max_state:
            self.max_state = slot

    def build(self, sorted_keys_and_out_ids: list[tuple[str, int]]) -> tuple[array, array, array]:
        # Build compact in-memory prefix trie over integer character codes (1..27)
        # Each node is [out_id, children_dict]
        root: list = [-1, {}]
        for key, out_id in sorted_keys_and_out_ids:
            node = root
            valid = True
            for ch in key:
                c = char_to_code(ch)
                if c == 0:
                    valid = False
                    break
                children = node[1]
                nxt = children.get(c)
                if nxt is None:
                    nxt = [-1, {}]
                    children[c] = nxt
                node = nxt
            if valid:
                node[0] = out_id

        bfs = deque([(0, root)])
        check = self.check
        base = self.base
        output = self.output
        next_free = self.next_free

        while bfs:
            state_idx, node = bfs.popleft()
            if node[0] != -1:
                output[state_idx] = node[0]
            children: dict[int, list] = node[1]
            if not children:
                continue

            codes = sorted(children.keys())
            first_c = codes[0]
            rest_codes = codes[1:]

            slot = next_free[0]
            b = 1
            while True:
                if slot == -1:
                    self._grow(self.cap * 2)
                    check = self.check
                    base = self.base
                    output = self.output
                    next_free = self.next_free
                    slot = next_free[0]

                cand_b = slot - first_c
                if cand_b >= 1:
                    if cand_b + 28 >= self.cap:
                        self._grow(cand_b + 64)
                        check = self.check
                        base = self.base
                        output = self.output
                        next_free = self.next_free
                    conflict = False
                    for rc in rest_codes:
                        if check[cand_b + rc] != -1:
                            conflict = True
                            break
                    if not conflict:
                        b = cand_b
                        break
                slot = next_free[slot]

            base[state_idx] = b
            for c in codes:
                nxt_state = b + c
                self._alloc_slot(nxt_state)
                check[nxt_state] = state_idx
                bfs.append((nxt_state, children[c]))

        final_len = self.max_state + 1
        return base[:final_len], check[:final_len], output[:final_len]


def compile_pkdict(
    unigrams_tsv: pathlib.Path,
    bigrams_tsv: pathlib.Path,
    output_pkdict: pathlib.Path,
    abbr_top_k: int = 25_000,
) -> None:
    t0 = time.perf_counter()

    # 1. Parse unigrams.tsv
    raw_rows: list[tuple[str, str, int, str]] = []
    total_freq = 0
    char_8105_seen: set[str] = set()
    en_count = 0

    with unigrams_tsv.open("r", encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 4:
                continue
            word, py, freq_s, layer = parts[0], parts[1], parts[2], parts[3]
            freq = max(1, int(freq_s))
            raw_rows.append((word, py, freq, layer))
            total_freq += freq
            if layer == "L1_CHAR_8105":
                char_8105_seen.add(word)
            elif layer == "L3_EN":
                en_count += 1

    log_norm = math.log(FREQ_SCALE)  # freq 列是 P * FREQ_SCALE，还原成真实对数概率

    # Assign canonical word_id (0 .. word_count - 1) sorted by max frequency descending
    word_best_info: dict[str, tuple[int, str, int]] = {}  # word -> (best_freq, best_py, word_flags)
    for word, py, freq, layer in raw_rows:
        wflag = 0
        if layer.startswith("L1_CHAR"):
            wflag = ENTRY_SINGLE_CHAR
        elif layer == "L1_PHRASE":
            wflag = ENTRY_PHRASE
        elif layer == "L3_EN":
            wflag = ENTRY_ENGLISH

        prev = word_best_info.get(word)
        if prev is None or freq > prev[0]:
            word_best_info[word] = (freq, py, wflag | (prev[2] if prev else 0))
        else:
            word_best_info[word] = (prev[0], prev[1], prev[2] | wflag)

    sorted_words = sorted(word_best_info.items(), key=lambda kv: kv[1][0], reverse=True)
    word_to_id: dict[str, int] = {}
    for wid, (word, _) in enumerate(sorted_words):
        word_to_id[word] = wid

    # Build String Pool (deduplicated null-terminated UTF-8 strings for words + canonical pinyins)
    strpool = bytearray()
    str_offsets: dict[str, int] = {}

    def intern_str(s: str) -> int:
        off = str_offsets.get(s)
        if off is not None:
            return off
        off = len(strpool)
        encoded = s.encode("utf-8") + b"\x00"
        strpool.extend(encoded)
        str_offsets[s] = off
        return off

    lexicon_bytes = bytearray()
    for word, (best_freq, best_py, wflags) in sorted_words:
        w_off = intern_str(word)
        py_off = intern_str(best_py)
        w_utf8 = word.encode("utf-8")
        log_p = math.log(best_freq) - log_norm
        q_w = quantize_u8(log_p, UNI_QMIN, UNI_QMAX)
        lexicon_bytes.extend(
            WORD_STRUCT.pack(
                w_off,
                py_off,
                min(255, len(w_utf8)),
                min(255, len(word)),
                q_w,
                wflags & 0xFF,
            )
        )

    # 2. Build Trie key -> postings list (with Top 25,000 multi-char abbreviation index)
    key_postings: dict[str, list[tuple[int, int, int]]] = defaultdict(list)
    seen_key_word: set[tuple[str, int]] = set()

    def add_posting(tkey: str, wid: int, q_w: int, eflags: int) -> None:
        if not tkey or (tkey, wid) in seen_key_word:
            return
        seen_key_word.add((tkey, wid))
        key_postings[tkey].append((wid, q_w, eflags))

    phrase_rows_for_abbr: list[tuple[int, str, int, int]] = []  # (freq, py_with_apo, wid, q_w)

    for word, py, freq, layer in raw_rows:
        wid = word_to_id[word]
        log_p = math.log(freq) - log_norm
        q_w = quantize_u8(log_p, UNI_QMIN, UNI_QMAX)

        if layer.startswith("L1_CHAR"):
            add_posting(py, wid, q_w, ENTRY_SINGLE_CHAR)
        elif layer == "L3_EN":
            add_posting(py, wid, q_w, ENTRY_ENGLISH)
        elif layer == "L1_PHRASE":
            sylls = [s for s in py.split("'") if s]
            clean_py = "".join(sylls)
            has_vowel_boundary = any(s[0] in ("a", "e", "o") for s in sylls[1:])

            # Full concatenated pinyin key
            p_flags = ENTRY_PHRASE | (ENTRY_APOSTROPHE if has_vowel_boundary else 0)
            add_posting(clean_py, wid, q_w, p_flags)

            # Explicit apostrophe key for vowel-initial internal syllables & classic nasal ambiguities (fang'an / fan'gan)
            has_nasal_ambig = any(
                sylls[idx].endswith(("n", "ng")) and sylls[idx + 1][0] in ("g", "a", "e", "o")
                for idx in range(len(sylls) - 1)
            )
            if (has_vowel_boundary or has_nasal_ambig) and len(sylls) <= 4:
                add_posting(py, wid, min(255, q_w + 8), ENTRY_PHRASE)

            if len(sylls) >= 2:
                phrase_rows_for_abbr.append((freq, py, wid, q_w))

    # Strictly index ONLY top `abbr_top_k` (25,000) high-frequency multi-character phrases for initial abbreviation
    phrase_rows_for_abbr.sort(key=lambda x: x[0], reverse=True)
    abbr_words_indexed = 0
    seen_abbr_wids: set[int] = set()
    for _freq, py, wid, q_w in phrase_rows_for_abbr:
        if wid in seen_abbr_wids:
            continue
        seen_abbr_wids.add(wid)
        sylls = [s for s in py.split("'") if s]
        abbr_key = "".join(s[0] for s in sylls)
        if len(abbr_key) >= 2:
            add_posting(abbr_key, wid, max(0, q_w - 18), ENTRY_ABBR | ENTRY_PHRASE)
            abbr_words_indexed += 1
            if abbr_words_indexed >= abbr_top_k:
                break

    # Sort postings within each key by quantized weight descending (and exact before abbr)
    sorted_keys = sorted(key_postings.keys())
    spans_bytes = bytearray()
    postings_bytes = bytearray()
    trie_input: list[tuple[str, int]] = []

    cur_posting_idx = 0
    for span_id, tkey in enumerate(sorted_keys):
        plist = key_postings[tkey]
        plist.sort(key=lambda item: ((0 if (item[2] & ENTRY_ABBR) else 1), item[1], -item[0]), reverse=True)
        plist = plist[:24]  # Cap per-key homophone bucket to keep postings compact & fast

        kflags = 0
        for _wid, _qw, ef in plist:
            kflags |= ef
        spans_bytes.extend(SPAN_STRUCT.pack(cur_posting_idx, len(plist), kflags & 0xFFFF))
        for wid, qw, ef in plist:
            postings_bytes.extend(POSTING_STRUCT.pack(wid, qw, ef & 0xFF, 0))
        cur_posting_idx += len(plist)
        trie_input.append((tkey, span_id))

    t_trie0 = time.perf_counter()
    dat_builder = FastDoubleArrayTrieBuilder(initial_cap=524288)
    base_arr, check_arr, out_arr = dat_builder.build(trie_input)
    t_trie1 = time.perf_counter()

    # 3. Parse & quantize 2-gram transition table sorted by (prev_word_id, next_word_id)
    bigram_records: list[tuple[int, int, int, int]] = []
    seen_bg: set[tuple[int, int]] = set()
    with bigrams_tsv.open("r", encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 3:
                continue
            w1, w2, lp_s = parts[0], parts[1], parts[2]
            id1 = BIGRAM_BOS_ID if w1 == "<s>" else word_to_id.get(w1)
            id2 = BIGRAM_BACKOFF_ID if w2 == "<bo>" else word_to_id.get(w2)
            if id1 is None or id2 is None or (id1, id2) in seen_bg:
                continue
            seen_bg.add((id1, id2))
            q_prob = quantize_u8(float(lp_s), BI_QMIN, BI_QMAX)
            bigram_records.append((id1, id2, q_prob, BIGRAM_FLAG_BACKOFF if w2 == "<bo>" else 0))

    bigram_records.sort(key=lambda rec: (rec[0], rec[1]))
    bigram_bytes = bytearray()
    for id1, id2, qp, bflags in bigram_records:
        bigram_bytes.extend(BIGRAM_STRUCT.pack(id1, id2, qp, bflags, 0))

    # 4. Assemble 64-byte aligned binary sections
    body = bytearray()

    def append_section(raw_bytes: bytes | bytearray) -> int:
        pad_to_64(body)
        sec_offset = PKDICT_HEADER_SIZE + len(body)
        assert sec_offset % ALIGNMENT == 0
        body.extend(raw_bytes)
        return sec_offset

    trie_base_off = append_section(base_arr.tobytes())
    trie_check_off = append_section(check_arr.tobytes())
    trie_out_off = append_section(out_arr.tobytes())
    spans_off = append_section(spans_bytes)
    postings_off = append_section(postings_bytes)
    lexicon_off = append_section(lexicon_bytes)
    strpool_raw_size = len(strpool)
    strpool_off = append_section(strpool)
    bigram_off = append_section(bigram_bytes)
    pad_to_64(body)

    file_size = PKDICT_HEADER_SIZE + len(body)
    assert file_size % ALIGNMENT == 0
    body_crc = compute_crc32(body)

    flags = (
        (FLAG_TGHZ_8105_COMPLETE if len(char_8105_seen) >= 8105 else 0)
        | FLAG_ABBR_TOP25K
        | FLAG_QUANT8_BIGRAM
        | FLAG_MODELESS_ENGLISH
    )

    # Pack header with zeroed header_crc32 first, then compute header_crc32
    provisional_hdr = HEADER_STRUCT.pack(
        PKDICT_MAGIC,
        PKDICT_VERSION,
        flags,
        PKDICT_HEADER_SIZE,
        file_size,
        body_crc,
        0,  # header_crc32 placeholder
        trie_base_off,
        trie_check_off,
        trie_out_off,
        len(base_arr),
        len(trie_input),
        spans_off,
        postings_off,
        cur_posting_idx,
        len(sorted_words),
        lexicon_off,
        strpool_off,
        strpool_raw_size,
        bigram_off,
        len(bigram_records),
        len(char_8105_seen),
        abbr_words_indexed,
        en_count,
        UNI_QMIN,
        UNI_QMAX,
        BI_QMIN,
        BI_QMAX,
        b"\x00" * 40,
    )
    hdr_crc = compute_crc32(provisional_hdr)

    final_hdr = HEADER_STRUCT.pack(
        PKDICT_MAGIC,
        PKDICT_VERSION,
        flags,
        PKDICT_HEADER_SIZE,
        file_size,
        body_crc,
        hdr_crc,
        trie_base_off,
        trie_check_off,
        trie_out_off,
        len(base_arr),
        len(trie_input),
        spans_off,
        postings_off,
        cur_posting_idx,
        len(sorted_words),
        lexicon_off,
        strpool_off,
        strpool_raw_size,
        bigram_off,
        len(bigram_records),
        len(char_8105_seen),
        abbr_words_indexed,
        en_count,
        UNI_QMIN,
        UNI_QMAX,
        BI_QMIN,
        BI_QMAX,
        b"\x00" * 40,
    )

    output_pkdict.parent.mkdir(parents=True, exist_ok=True)
    with output_pkdict.open("wb") as out_f:
        out_f.write(final_hdr)
        out_f.write(body)

    dt = time.perf_counter() - t0
    size_mb = file_size / (1024 * 1024)
    print("====================================================")
    print(f"[build_pkdict] Compiled:          {output_pkdict}")
    print(f"[build_pkdict] Total Size:        {file_size:,} bytes ({size_mb:.2f} MB, 64B aligned)")
    print(f"[build_pkdict] DAT States:        {len(base_arr):,} (keys={len(trie_input):,}, built in {t_trie1 - t_trie0:.2f}s)")
    print(f"[build_pkdict] Lexicon Words:     {len(sorted_words):,} (TGHZ-8105={len(char_8105_seen)}, EN={en_count:,})")
    print(f"[build_pkdict] Abbr Indexed:      {abbr_words_indexed:,} multi-char words")
    print(f"[build_pkdict] Quantized Bigrams: {len(bigram_records):,} pairs ({len(bigram_bytes)/(1024*1024):.2f} MB)")
    print(f"[build_pkdict] CRC32:             header=0x{hdr_crc:08X}, body=0x{body_crc:08X}")
    print(f"[build_pkdict] Elapsed:           {dt:.2f}s")
    print("====================================================")


def main() -> None:
    parser = argparse.ArgumentParser(description="Compile PureKey binary dictionary purekey.pkdict.")
    parser.add_argument("--unigrams", type=pathlib.Path, required=True)
    parser.add_argument("--bigrams", type=pathlib.Path, required=True)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    parser.add_argument("--abbr-top-k", type=int, default=25_000)
    args = parser.parse_args()
    compile_pkdict(args.unigrams, args.bigrams, args.output, args.abbr_top_k)


if __name__ == "__main__":
    main()

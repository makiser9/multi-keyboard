#!/usr/bin/env python3
"""Offline corpus cleaner & TSV builder for PureKey (`tools/dict_builder/prepare_corpus.py`).

Builds standardized TSV files from compliant open-source dictionaries:
  1. `unigrams.tsv` — 8,105 TGHZ-2013 chars + cleaned Chinese words (with pinyin) + 20k English words.
     This is the *candidate lexicon*: tools/lm_builder/train_lm.py decides which words ship and estimates
     their real frequencies and word-pair probabilities from text. Run with `--phrases 3000000` to export
     every candidate.
  2. `domain_tech_pack.tsv` — Optional standalone vertical domain lexicon pack

Word-pair statistics are no longer produced here: the old ones were synthesised from dictionary entries
rather than counted from text, and typing accuracy on real sentences suffered for it.
"""

from __future__ import annotations
import argparse
import pathlib
import re

TONE_MAP = str.maketrans({
    "ā": "a", "á": "a", "ǎ": "a", "à": "a",
    "ō": "o", "ó": "o", "ǒ": "o", "ò": "o",
    "ē": "e", "é": "e", "ě": "e", "è": "e", "ê": "e",
    "ī": "i", "í": "i", "ǐ": "i", "ì": "i",
    "ū": "u", "ú": "u", "ǔ": "u", "ù": "u",
    "ǖ": "v", "ǘ": "v", "ǚ": "v", "ǜ": "v", "ü": "v",
    "ń": "n", "ň": "n", "ǹ": "n", "ḿ": "m",
})

CJK_RE = re.compile(r"^[\u3400-\u9fff\U00020000-\U000323af]+$")
DIRTY_SUBSTRINGS = ("赌博", "色情", "裸聊", "博彩", "代孕", "淫秽")


def normalize_syllable(raw: str) -> str:
    s = raw.strip().lower().translate(TONE_MAP)
    s = re.sub(r"[0-5]", "", s)
    if s == "lve":
        s = "lue"
    elif s == "nve":
        s = "nue"
    return re.sub(r"[^a-z]", "", s)


def load_tghz_8105(tghz_path: pathlib.Path) -> dict[str, list[str]]:
    """Parse `tghz2013_8105.txt` -> {char: [syllable1, ...]} (exact 8,105 chars)."""
    chars: dict[str, list[str]] = {}
    for line in tghz_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        # Format: U+3447: zhòu  # 㑇
        code_part, rest = line.split(":", 1)
        cp = int(code_part.strip().replace("U+", ""), 16)
        ch = chr(cp)
        py_part = rest.split("#", 1)[0].strip()
        sylls: list[str] = []
        for tok in py_part.split(","):
            norm = normalize_syllable(tok)
            if norm and norm not in sylls:
                sylls.append(norm)
        chars[ch] = sylls or ["yi"]
    assert len(chars) == 8105, f"Expected 8,105 TGHZ chars, got {len(chars)}"
    return chars


def iter_rime_yaml(yaml_path: pathlib.Path):
    """Yield data rows after `...` YAML frontmatter."""
    in_body = False
    with yaml_path.open("r", encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not in_body:
                if line == "...":
                    in_body = True
                continue
            if not line or line.startswith("#"):
                continue
            yield line.split("\t")


def prepare_corpus(
    tghz_path: pathlib.Path,
    rime_dir: pathlib.Path,
    out_dir: pathlib.Path,
    target_phrases: int = 115_000,
    target_english: int = 20_000,
) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    tghz_chars = load_tghz_8105(tghz_path)

    # 1. Single-character readings & frequencies (100% covering all 8,105 TGHZ chars)
    char_freq: dict[tuple[str, str], int] = {}
    primary_char_py: dict[str, tuple[str, int]] = {}

    dict_8105 = rime_dir / "cn_dicts" / "8105.dict.yaml"
    if dict_8105.exists():
        for parts in iter_rime_yaml(dict_8105):
            if len(parts) < 2:
                continue
            ch = parts[0].strip()
            py = normalize_syllable(parts[1])
            wt = int(parts[2]) if len(parts) >= 3 and parts[2].isdigit() else 50
            if len(ch) == 1 and py:
                char_freq[(ch, py)] = max(char_freq.get((ch, py), 0), max(1, wt))
                if ch not in primary_char_py or wt > primary_char_py[ch][1]:
                    primary_char_py[ch] = (py, wt)

    # Ensure every single one of the 8,105 TGHZ characters has at least one reading
    for ch, sylls in tghz_chars.items():
        has_any = any((ch, s) in char_freq for s in sylls)
        if not has_any:
            char_freq[(ch, sylls[0])] = 10
            primary_char_py[ch] = (sylls[0], 10)
        elif ch not in primary_char_py:
            primary_char_py[ch] = (sylls[0], 10)

    # Calibrate essential single characters for disambiguation & high-frequency typing
    essential_chars = [
        ("的", "de", 95_000_000), ("一", "yi", 48_000_000), ("是", "shi", 46_000_000),
        ("不", "bu", 38_000_000), ("了", "le", 36_000_000), ("在", "zai", 34_000_000),
        ("人", "ren", 30_000_000), ("有", "you", 29_000_000), ("我", "wo", 28_000_000),
        ("他", "ta", 25_000_000), ("这", "zhe", 24_000_000), ("中", "zhong", 22_000_000),
        ("去", "qu", 18_500_000), ("先", "xian", 16_800_000), ("现", "xian", 14_200_000),
        ("线", "xian", 11_000_000), ("素", "su", 4_500_000), ("键", "jian", 4_200_000),
    ]
    for ch, py, wt in essential_chars:
        char_freq[(ch, py)] = max(char_freq.get((ch, py), 0), wt)

    # 2. Multi-character Chinese phrases from base.dict.yaml & ext.dict.yaml
    phrase_map: dict[tuple[str, str], int] = {}

    for dict_name, scale in [("base.dict.yaml", 1.0), ("ext.dict.yaml", 0.35)]:
        dpath = rime_dir / "cn_dicts" / dict_name
        if not dpath.exists():
            continue
        for parts in iter_rime_yaml(dpath):
            if len(parts) < 2:
                continue
            word = parts[0].strip()
            wlen = len(word)
            if wlen < 2 or wlen > 8:
                continue
            if not CJK_RE.match(word):
                continue
            # 长串数字词（一九九七、三百六十五）不收；十二、三十、一百这类短数词要收
            if wlen > 3 and set(word) <= set("〇一二三四五六七八九十百千万亿零"):
                continue
            if any(bad in word for bad in DIRTY_SUBSTRINGS):
                continue

            raw_sylls = [normalize_syllable(x) for x in parts[1].split()]
            if len(raw_sylls) != wlen or any(not s for s in raw_sylls):
                continue
            raw_wt = int(parts[2]) if len(parts) >= 3 and parts[2].isdigit() else 10
            wt = max(1, int(raw_wt * scale))

            py_joined = "'".join(raw_sylls)
            key = (word, py_joined)
            if wt > phrase_map.get(key, 0):
                phrase_map[key] = wt

    # Curated PureKey core vocabulary & explicit apostrophe disambiguation words
    curated_phrases = [
        ("素键", "su'jian", 2_600_000),
        ("速建", "su'jian", 120_000),
        ("素简", "su'jian", 95_000),
        ("你好", "ni'hao", 3_800_000),
        ("中文", "zhong'wen", 3_500_000),
        ("重温", "chong'wen", 220_000),
        ("重温", "zhong'wen", 180_000),
        ("输入法", "shu'ru'fa", 2_400_000),
        ("不联网", "bu'lian'wang", 1_900_000),
        ("隐私", "yin'si", 2_100_000),
        ("本地", "ben'di", 2_200_000),
        ("离线", "li'xian", 2_100_000),
        ("免费", "mian'fei", 2_000_000),
        ("极简", "ji'jian", 1_600_000),
        ("词库", "ci'ku", 1_500_000),
        ("双数组", "shuang'shu'zu", 680_000),
        ("内存映射", "nei'cun'ying'she", 640_000),
        ("雾凇拼音", "wu'song'pin'yin", 620_000),
        ("反重力", "fan'zhong'li", 580_000),
        ("西安", "xi'an", 1_950_000),
        ("方案", "fang'an", 2_350_000),
        ("反感", "fan'gan", 1_450_000),
        ("长安", "chang'an", 1_250_000),
        ("晚安", "wan'an", 1_350_000),
        ("天安门", "tian'an'men", 1_300_000),
        ("今天", "jin'tian", 4_200_000),
        ("晚上", "wan'shang", 3_600_000),
        ("吃什么", "chi'shen'me", 2_900_000),
        ("什么", "shen'me", 4_500_000),
        ("为什么", "wei'shen'me", 3_100_000),
        ("很好用", "hen'hao'yong", 1_500_000),
        ("很安全", "hen'an'quan", 1_400_000),
    ]
    for w, py_s, wt in curated_phrases:
        phrase_map[(w, py_s)] = max(phrase_map.get((w, py_s), 0), wt)

    # Keep top `target_phrases` multi-character Chinese words by weight (preferring 2..4 char common words)
    # Note: lower-weight redundant 4-char time compounds like 今天晚上 are demoted so 2-char + 2-gram segmentation stays crisp
    if ("今天晚上", "jin'tian'wan'shang") in phrase_map:
        phrase_map[("今天晚上", "jin'tian'wan'shang")] = min(phrase_map[("今天晚上", "jin'tian'wan'shang")], 18_000)

    sorted_phrases = sorted(phrase_map.items(), key=lambda kv: (kv[1], -len(kv[0][0])), reverse=True)
    selected_phrases = sorted_phrases[:target_phrases]

    # Build fast lookup set of known Chinese vocabulary words (single chars + selected phrases)
    vocab_words: dict[str, int] = {}
    for (ch, _py), wt in char_freq.items():
        vocab_words[ch] = max(vocab_words.get(ch, 0), wt)
    for (w, _py), wt in selected_phrases:
        vocab_words[w] = max(vocab_words.get(w, 0), wt)

    # 3. L3 Parallel Modeless English & Tech Mixed Layer (20,000 entries)
    en_map: dict[tuple[str, str], int] = {}
    curated_en = [
        ("ClickType", "clicktype", 960_000),
        ("iOS", "ios", 950_000),
        ("offline", "offline", 880_000),
        ("PureKey", "purekey", 920_000),
        ("iPhone", "iphone", 900_000),
        ("iPad", "ipad", 820_000),
        ("macOS", "macos", 840_000),
        ("GitHub", "github", 870_000),
        ("WiFi", "wifi", 830_000),
        ("PDF", "pdf", 810_000),
        ("SQLite", "sqlite", 760_000),
        ("Swift", "swift", 790_000),
        ("Apple", "apple", 860_000),
        ("privacy", "privacy", 800_000),
        ("keyboard", "keyboard", 780_000),
        ("local", "local", 770_000),
        ("mmap", "mmap", 740_000),
        ("Trie", "trie", 730_000),
        ("Rime", "rime", 720_000),
        ("API", "api", 750_000),
        ("AI", "ai", 740_000),
        ("UI", "ui", 720_000),
        ("OK", "ok", 760_000),
        ("hello", "hello", 850_000),
        ("world", "world", 830_000),
    ]
    for surf, k, wt in curated_en:
        en_map[(surf, k)] = wt

    for en_file in ["en.dict.yaml", "en_ext.dict.yaml"]:
        epath = rime_dir / "en_dicts" / en_file
        if not epath.exists():
            continue
        rank = 0
        for parts in iter_rime_yaml(epath):
            surf = parts[0].strip()
            raw_k = (parts[1].strip() if len(parts) >= 2 else surf).lower()
            clean_k = re.sub(r"[^a-z]", "", raw_k)
            if len(clean_k) < 3 or len(clean_k) > 18 or len(surf) > 24:
                continue
            if not re.match(r"^[A-Za-z0-9._+-]+$", surf):
                continue
            rank += 1
            wt = max(50, 500_000 - rank * 18)
            if (surf, clean_k) not in en_map:
                en_map[(surf, clean_k)] = wt
            if len(en_map) >= target_english:
                break
        if len(en_map) >= target_english:
            break

    selected_en = sorted(en_map.items(), key=lambda kv: kv[1], reverse=True)[:target_english]

    # Write `unigrams.tsv`
    unigram_path = out_dir / "unigrams.tsv"
    with unigram_path.open("w", encoding="utf-8") as f:
        f.write("# word\tpinyin\tfreq\tlayer\n")
        for (ch, py), wt in sorted(char_freq.items(), key=lambda kv: kv[1], reverse=True):
            layer = "L1_CHAR_8105" if ch in tghz_chars else "L1_CHAR"
            f.write(f"{ch}\t{py}\t{wt}\t{layer}\n")
        for (w, py_s), wt in selected_phrases:
            f.write(f"{w}\t{py_s}\t{wt}\tL1_PHRASE\n")
        for (surf, k), wt in selected_en:
            f.write(f"{surf}\t{k}\t{wt}\tL3_EN\n")

    # Export standalone optional vertical domain tech pack (`domain_tech_pack.tsv`)
    tech_pack_path = out_dir / "domain_tech_pack.tsv"
    with tech_pack_path.open("w", encoding="utf-8") as f:
        f.write("# PureKey Optional Vertical Pack: Computer Science & iOS Engineering\n")
        for w, py_s, wt in [
            ("双数组字典树", "shuang'shu'zu'zi'dian'shu", 9000),
            ("维特比解码", "wei'te'bi'jie'ma", 8800),
            ("零拷贝内存映射", "ling'kao'bei'nei'cun'ying'she", 9200),
            ("高斯触点模型", "gao'si'chu'dian'mo'xing", 8500),
            ("指数时间衰减", "zhi'shu'shi'jian'shuai'jian", 8400),
            ("键盘扩展沙盒", "jian'pan'kuo'zhan'sha'he", 8600),
        ]:
            f.write(f"{w}\t{py_s}\t{wt}\n")

    print(f"[prepare_corpus] TGHZ-2013 chars verified: {len(tghz_chars)} (readings={len(char_freq)})")
    print(f"[prepare_corpus] Cleaned Chinese phrases:  {len(selected_phrases)}")
    print(f"[prepare_corpus] Modeless English words:   {len(selected_en)}")
    print(f"[prepare_corpus] Output written to:        {out_dir}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Prepare PureKey standard TSV corpus.")
    parser.add_argument("--tghz", type=pathlib.Path, required=True, help="Path to tghz2013_8105.txt")
    parser.add_argument("--rime-dir", type=pathlib.Path, required=True, help="Path to rime-ice root")
    parser.add_argument("--out-dir", type=pathlib.Path, required=True, help="Output directory for TSVs")
    parser.add_argument("--phrases", type=int, default=115_000)
    parser.add_argument("--english", type=int, default=20_000)
    args = parser.parse_args()
    prepare_corpus(args.tghz, args.rime_dir, args.out_dir, args.phrases, args.english)


if __name__ == "__main__":
    main()

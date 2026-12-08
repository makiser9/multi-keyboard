#!/usr/bin/env python3
"""Binary specification and quantization helpers for PureKey `purekey.pkdict` (v1)."""

from __future__ import annotations
import struct
import zlib

PKDICT_MAGIC = b"PKDC"
PKDICT_VERSION = 1
PKDICT_HEADER_SIZE = 192  # 3 * 64-byte cache lines
ALIGNMENT = 64

# Header flags
FLAG_TGHZ_8105_COMPLETE = 0x01
FLAG_ABBR_TOP25K = 0x02
FLAG_QUANT8_BIGRAM = 0x04
FLAG_MODELESS_ENGLISH = 0x08

# Entry / Word flags
ENTRY_SINGLE_CHAR = 0x01
ENTRY_PHRASE = 0x02
ENTRY_ABBR = 0x04
ENTRY_ENGLISH = 0x08
ENTRY_APOSTROPHE = 0x10

# Quantization ranges (Heafield 2011 / KenLM 8-bit linear logP quantization)
# 词频与搭配都存真实的自然对数概率（由 tools/lm_builder/train_lm.py 从语料统计得到）
UNI_QMIN = -23.5
UNI_QMAX = -1.5
BI_QMIN = -16.0
BI_QMAX = 0.0

# unigrams.tsv 的 freq 列 = P(词, 读音) * FREQ_SCALE
FREQ_SCALE = 10_000_000_000

# 二元表里的两个保留词号：分句开头 <s> 作为前词；<bo> 作为后词时，该条存的是前词的回退权重
BIGRAM_BOS_ID = 0xFFFFFFFE
BIGRAM_BACKOFF_ID = 0xFFFFFFFF
BIGRAM_FLAG_BACKOFF = 0x01

# Little-endian 192-byte PKDictHeader struct format
# 4s I I I Q I I  Q Q Q I I  Q Q I I  Q Q Q  Q I I  I I f f f f  40s
HEADER_STRUCT = struct.Struct("<4sIIIQIIQQQIIQQIIQQQQIIIIffff40s")
assert HEADER_STRUCT.size == PKDICT_HEADER_SIZE, f"Unexpected header size: {HEADER_STRUCT.size}"

SPAN_STRUCT = struct.Struct("<IHH")       # start_idx, count, key_flags (8B)
POSTING_STRUCT = struct.Struct("<IBBH")   # word_id, q_weight, entry_flags, reserved (8B)
WORD_STRUCT = struct.Struct("<IIBBBB")    # word_off, py_off, byte_len, char_len, q_weight, flags (12B)
BIGRAM_STRUCT = struct.Struct("<IIBBH")   # prev_word_id, next_word_id, q_prob, flags, reserved (12B)


def align64(offset: int) -> int:
    rem = offset % ALIGNMENT
    return offset if rem == 0 else offset + (ALIGNMENT - rem)


def pad_to_64(buf: bytearray) -> None:
    rem = len(buf) % ALIGNMENT
    if rem != 0:
        buf.extend(b"\x00" * (ALIGNMENT - rem))


def quantize_u8(val: float, qmin: float, qmax: float) -> int:
    clamped = max(qmin, min(qmax, val))
    norm = (clamped - qmin) / (qmax - qmin)
    return int(round(norm * 255.0))


def dequantize_u8(q: int, qmin: float, qmax: float) -> float:
    return qmin + (q / 255.0) * (qmax - qmin)


def char_to_code(ch: str) -> int:
    if ch == "'":
        return 27
    o = ord(ch) - 96
    return o if 1 <= o <= 26 else 0


def compute_crc32(data: bytes | memoryview) -> int:
    return zlib.crc32(data) & 0xFFFFFFFF

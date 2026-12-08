#!/usr/bin/env python3
"""把各公开语料抽成"每行一个纯汉字分句"的文本，供 segcount 分词计数。

用法: extract_corpus.py <语料根目录> <输出目录> [--exclude 评测集.tsv ...]
语料根目录的布局见 README.md；缺失的来源会被跳过。评测集里的分句会从训练文本中剔除。
"""
from __future__ import annotations
import argparse, csv, json, pathlib, re, sys

CJK = re.compile(r"[一-龥]+")
csv.field_size_limit(1 << 30)


def news(root):
    p = root / "git/Automatic-Corpus-Generation/corpus/train.sgml"
    sent = re.compile(r"<SENTENCE>(.*?)</SENTENCE>", re.S)
    text = re.compile(r"<TEXT>(.*?)</TEXT>", re.S)
    mist = re.compile(r"<LOCATION>(\d+)</LOCATION>\s*<WRONG>(.*?)</WRONG>\s*<CORRECTION>(.*?)</CORRECTION>", re.S)
    for m in sent.finditer(p.read_text(encoding="utf-8", errors="ignore")):
        t = text.search(m.group(1))
        if not t:
            continue
        chars = list(t.group(1))
        # 该语料人为注入了错别字，按标注还原成正确文本
        for loc, wrong, corr in mist.findall(m.group(1)):
            i = int(loc) - 1
            if 0 <= i < len(chars) and chars[i] == wrong and len(corr) == 1:
                chars[i] = corr
        yield "".join(chars)


def conv(path, encoding="utf-8", dedupe=False):
    seen = set()
    with open(path, encoding=encoding, errors="ignore") as f:
        for line in f:
            if not line.startswith("M "):
                continue
            s = line[2:].strip().replace("/", "")
            if dedupe:
                if s in seen:
                    continue
                seen.add(s)
            yield s


def movie(root):
    return conv(root / "git/unz/dgk_shooter_min.conv")


def chat(root):
    return conv(root / "git/unz/xiaohuangji50w_nofenci.conv", dedupe=True)


def novel(root):
    for p in sorted((root / "git/NovelConversationCorpus/Output").glob("*.txt")):
        yield from conv(p, encoding="gb18030")


def instruct(root):
    for name in ("Instruction-Tuning-with-GPT-4_GPT-4-LLM_main_data_alpaca_gpt4_data_zh.json",
                 "ymcui_Chinese-LLaMA-Alpaca_main_data_alpaca_data_zh_51k.json"):
        for row in json.load(open(root / name, encoding="utf-8")):
            for k in ("instruction", "input", "output"):
                yield row.get(k) or ""


def headline(root):
    with open(root / "649453932_Chinese-Text-Classification-Pytorch_master_THUCNews_data_train.txt", encoding="utf-8") as f:
        for line in f:
            yield line.rsplit("\t", 1)[0]


def question(root):
    with open(root / "IceFlameWorm_NLP_Datasets_master_LCQMC_train.txt", encoding="utf-8", errors="ignore") as f:
        for line in f:
            parts = line.split("\t")
            yield from parts[:2]


def wiki(root):
    data = json.load(open(root / "ymcui_cmrc2018_master_squad-style-data_cmrc2018_train.json", encoding="utf-8"))
    for art in data["data"]:
        for para in art["paragraphs"]:
            yield para["context"]
            for qa in para["qas"]:
                yield qa["question"]


def dialog(root):
    for dom in ("film", "music", "travel"):
        for sess in json.load(open(root / f"git/KdConv/data/{dom}/train.json", encoding="utf-8")):
            for msg in sess["messages"]:
                yield msg["message"]
    with open(root / "git/OCNLI/data/ocnli/train.50k.json", encoding="utf-8") as f:
        for line in f:
            row = json.loads(line)
            yield row["sentence1"]
            yield row["sentence2"]


def review(root):
    with open(root / "git/unz/online_shopping_10_cats.csv", encoding="utf-8", errors="ignore") as f:
        for row in csv.DictReader(f):
            if row.get("cat") != "酒店":  # 酒店评论留作评测，不进训练
                yield row.get("review") or ""


SOURCES = {"news": news, "movie": movie, "chat": chat, "novel": novel, "instruct": instruct,
           "headline": headline, "question": question, "wiki": wiki, "dialog": dialog, "review": review}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root", type=pathlib.Path)
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--exclude", type=pathlib.Path, nargs="*", default=[])
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    held_out = set()
    for p in args.exclude:
        held_out.update(line.split("\t")[0] for line in open(p, encoding="utf-8"))
    for name, gen in SOURCES.items():
        n = chars = dropped = 0
        try:
            with open(args.out / f"{name}.txt", "w", encoding="utf-8") as out:
                for text in gen(args.root):
                    for m in CJK.finditer(text):
                        s = m.group()
                        if len(s) > 60:
                            continue
                        if s in held_out:
                            dropped += 1
                            continue
                        out.write(s + "\n")
                        n += 1
                        chars += len(s)
        except FileNotFoundError as e:
            print(f"[extract] {name}: 跳过（缺文件 {e.filename}）", file=sys.stderr)
            continue
        print(f"[extract] {name}: {n:,} 分句 / {chars:,} 字，剔除评测分句 {dropped:,}")


if __name__ == "__main__":
    main()

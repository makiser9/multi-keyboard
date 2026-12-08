#!/usr/bin/env python3
"""从真实语料训练词库用的语言模型，产出 build_pkdict.py 直接可用的 unigrams.tsv / bigrams.tsv。

流程：
  1. 用雾凇拼音全量候选词（prepare_corpus.py --phrases 3000000 的输出）给语料分词，数每个词的真实出现次数；
  2. 按真实出现次数筛选词表（不再按词典自带权重截断）；
  3. 用筛好的词表重新分词，统计一元、二元词频（分句开头记作 <s>）；
  4. 二元概率用 Witten-Bell 插值平滑，按对似然的贡献裁剪到目标条数，并为每个前词存回退权重 <bo>。

输出的概率都是真实的自然对数概率：
  unigrams.tsv 第三列 = round(P(词, 读音) * FREQ_SCALE)
  bigrams.tsv         = 前词 \t 后词 \t ln P(后词 | 前词)；后词为 <bo> 的行是该前词的回退权重 ln bow
"""
from __future__ import annotations
import argparse, math, pathlib, subprocess, sys
from collections import defaultdict

FREQ_SCALE = 10_000_000_000
SOURCE_WEIGHTS = {  # 各类文本在模型里的目标占比：偏向口语和手机上常打的内容
    "movie": 0.22, "novel": 0.16, "chat": 0.10, "dialog": 0.06, "review": 0.12,
    "question": 0.12, "news": 0.08, "instruct": 0.07, "headline": 0.04, "wiki": 0.03,
}


def run_segcount(binary, lexicon, prefix, min_bigram, clause_dir):
    args = [str(binary), str(lexicon), str(prefix), str(min_bigram)]
    for name, w in SOURCE_WEIGHTS.items():
        p = clause_dir / f"{name}.txt"
        if p.exists():
            args.append(f"{name}={w}={p}")
    subprocess.run(args, check=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidates", type=pathlib.Path, required=True, help="全量候选 unigrams.tsv")
    ap.add_argument("--clauses", type=pathlib.Path, required=True, help="extract_corpus.py 的输出目录")
    ap.add_argument("--segcount", type=pathlib.Path, required=True, help="segcount 可执行文件")
    ap.add_argument("--work", type=pathlib.Path, required=True, help="中间文件目录")
    ap.add_argument("--out-dir", type=pathlib.Path, required=True)
    ap.add_argument("--min-word-count", type=float, default=5.0, help="词语进入词表所需的最少（加权）出现次数")
    ap.add_argument("--keep-unseen", type=int, default=15000, help="额外保留多少个语料未覆盖、但词典权重最高的词")
    ap.add_argument("--bigrams", type=int, default=2_000_000)
    ap.add_argument("--min-bigram-count", type=float, default=2.0)
    ap.add_argument("--wb-scale", type=float, default=2.0, help="Witten-Bell 平滑强度")
    ap.add_argument("--skip-pass1", action="store_true")
    ap.add_argument("--skip-pass2", action="store_true")
    args = ap.parse_args()
    args.work.mkdir(parents=True, exist_ok=True)
    args.out_dir.mkdir(parents=True, exist_ok=True)

    # 候选词：(词, 读音) -> 词典权重
    rows = []
    for line in open(args.candidates, encoding="utf-8"):
        if line.startswith("#"):
            continue
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= 4:
            rows.append((parts[0], parts[1], max(1, int(parts[2])), parts[3]))
    cn_rows = [r for r in rows if r[3] != "L3_EN"]
    en_rows = [r for r in rows if r[3] == "L3_EN"]
    dict_weight = defaultdict(int)
    for w, _py, wt, _layer in cn_rows:
        dict_weight[w] = max(dict_weight[w], wt)

    # 1. 全量候选分词，数真实词频
    lex1, pass1 = args.work / "lex1.tsv", args.work / "pass1"
    if not args.skip_pass1:
        with open(lex1, "w", encoding="utf-8") as f:
            for w, wt in dict_weight.items():
                f.write(f"{w}\t{wt}\n")
        run_segcount(args.segcount, lex1, pass1, 1e12, args.clauses)
    count1 = {}
    for line in open(f"{pass1}.uni.tsv", encoding="utf-8"):
        w, c = line.split("\t")[:2]
        count1[w] = float(c)

    # 2. 选词表：全部单字 + 语料里够常见的词 + 少量词典高权重词兜底
    chars = {w for w in dict_weight if len(w) == 1}
    seen = {w for w in dict_weight if len(w) > 1 and count1.get(w, 0.0) >= args.min_word_count}
    unseen = sorted((w for w in dict_weight if len(w) > 1 and w not in seen), key=lambda w: -dict_weight[w])
    vocab = chars | seen | set(unseen[: args.keep_unseen])
    print(f"[train_lm] 词表：单字 {len(chars):,} + 语料词 {len(seen):,} + 兜底词 {len(vocab) - len(chars) - len(seen):,}")

    # 3. 用最终词表重新分词并统计
    lex2, pass2 = args.work / "lex2.tsv", args.work / "pass2"
    if not args.skip_pass2:
        with open(lex2, "w", encoding="utf-8") as f:
            for w in vocab:
                f.write(f"{w}\t{count1.get(w, 0.0) + 0.5}\n")
        run_segcount(args.segcount, lex2, pass2, args.min_bigram_count, args.clauses)

    uni, foll_total, foll_types = {}, {}, {}
    for line in open(f"{pass2}.uni.tsv", encoding="utf-8"):
        w, c, ft, ty = line.rstrip("\n").split("\t")
        uni[w], foll_total[w], foll_types[w] = float(c), float(ft), int(ty)

    # 一元概率：真实计数 + 很小的先验（让没出现过的词仍按词典权重排出先后）
    ranked = sorted(vocab, key=lambda w: -dict_weight[w])
    prior = {w: 0.05 + 0.4 * (1.0 - i / len(ranked)) for i, w in enumerate(ranked)}
    mass = {w: uni.get(w, 0.0) + prior[w] for w in vocab}
    total = sum(mass.values())
    p_uni = {w: m / total for w, m in mass.items()}

    reading_sum = defaultdict(int)
    for w, _py, wt, _layer in cn_rows:
        reading_sum[w] += wt
    # 英文词不参与中文语言模型，沿用词典权重，按旧词库的量级换算成概率
    legacy_total = sum(sorted((wt for *_x, wt, _l in cn_rows), reverse=True)[:125_000]) + sum(r[2] for r in en_rows)

    with open(args.out_dir / "unigrams.tsv", "w", encoding="utf-8") as f:
        f.write(f"# word\tpinyin\tfreq\tlayer\tfreq = P(word, pinyin) * {FREQ_SCALE}\n")
        out = []
        for w, py, wt, layer in cn_rows:
            if w in vocab:
                out.append((p_uni[w] * wt / reading_sum[w], w, py, layer))
        for w, py, wt, layer in en_rows:
            out.append((wt / legacy_total, w, py, layer))
        out.sort(key=lambda r: -r[0])
        for p, w, py, layer in out:
            f.write(f"{w}\t{py}\t{max(1, round(p * FREQ_SCALE))}\t{layer}\n")

    # 4. 二元：Witten-Bell 插值  P(b|a) = (c(a,b) + k*T(a)*P(b)) / (C(a) + k*T(a))
    k = args.wb_scale
    cands = []
    for line in open(f"{pass2}.bi.tsv", encoding="utf-8"):
        a, b, c = line.rstrip("\n").split("\t")
        c = float(c)
        if b not in p_uni or (a != "<s>" and a not in p_uni):
            continue
        denom = foll_total[a] + k * foll_types[a]
        lp = math.log((c + k * foll_types[a] * p_uni[b]) / denom)
        lbo = math.log(k * foll_types[a] / denom) + math.log(p_uni[b])
        gain = c * (lp - lbo)   # 这条搭配相对"回退到一元"多解释了多少语料
        if gain > 0:
            cands.append((gain, a, b, lp))
    cands.sort(reverse=True)
    kept = cands[: args.bigrams]
    heads = {a for _g, a, _b, _lp in kept}
    with open(args.out_dir / "bigrams.tsv", "w", encoding="utf-8") as f:
        f.write("# prev_word\tnext_word\tln P(next|prev)；next 为 <bo> 时是 prev 的回退权重，prev 为 <s> 表示分句开头\n")
        for _g, a, b, lp in kept:
            f.write(f"{a}\t{b}\t{lp:.4f}\n")
        for a in heads:
            denom = foll_total[a] + k * foll_types[a]
            f.write(f"{a}\t<bo>\t{math.log(k * foll_types[a] / denom):.4f}\n")
    print(f"[train_lm] 二元候选 {len(cands):,}，保留 {len(kept):,}，带回退权重的前词 {len(heads):,}")


if __name__ == "__main__":
    main()

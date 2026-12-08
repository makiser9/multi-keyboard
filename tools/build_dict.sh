#!/usr/bin/env bash
# 用仓库自带的语言模型数据编译词库：tools/lm_builder/data/*.tsv.gz -> build/clicktype.pkdict
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/corpus
gunzip -c tools/lm_builder/data/unigrams.tsv.gz > build/corpus/unigrams.tsv
gunzip -c tools/lm_builder/data/bigrams.tsv.gz > build/corpus/bigrams.tsv
python3 tools/dict_builder/build_pkdict.py \
  --unigrams build/corpus/unigrams.tsv \
  --bigrams build/corpus/bigrams.tsv \
  --output build/clicktype.pkdict

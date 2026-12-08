# 语言模型构建

词库里的词频和词语搭配概率都是从真实文本数出来的。训练结果已随仓库提供
（`data/unigrams.tsv.gz`、`data/bigrams.tsv.gz`），日常只需要：

```bash
tools/build_dict.sh        # 生成 build/clicktype.pkdict（约 48 MB）
```

## 重新训练

1. 候选词表：`python3 tools/dict_builder/prepare_corpus.py --tghz tools/dict_builder/data/tghz2013_8105.txt --rime-dir <rime-ice> --out-dir <work>/cand --phrases 3000000`
2. 语料抽成分句：`python3 tools/lm_builder/extract_corpus.py <语料根目录> <work>/clauses --exclude <评测集.tsv>...`
3. 编译分词计数器：`g++ -O2 -std=c++17 tools/lm_builder/segcount.cpp -o <work>/segcount`
4. 训练：`python3 tools/lm_builder/train_lm.py --candidates <work>/cand/unigrams.tsv --clauses <work>/clauses --segcount <work>/segcount --work <work> --out-dir build/corpus`
5. 编译词库：`python3 tools/dict_builder/build_pkdict.py --unigrams build/corpus/unigrams.tsv --bigrams build/corpus/bigrams.tsv --output build/clicktype.pkdict`

当前模型用了约 1.27 亿字的公开语料（仓库里只保留统计结果，不含原文）：

| 类别 | 来源（GitHub 仓库） |
| --- | --- |
| 电影对白、聊天 | candlewill/Dialog_Corpus |
| 小说对话 | vangogh0318/NovelConversationCorpus |
| 新闻 | wdimmy/Automatic-Corpus-Generation |
| 新闻标题 | 649453932/Chinese-Text-Classification-Pytorch |
| 搜索问句 | IceFlameWorm/NLP_Datasets（LCQMC 训练集） |
| 商品评论 | SophonPlus/ChineseNlpCorpus（online_shopping_10_cats，去掉酒店类） |
| 说明文、问答 | Instruction-Tuning-with-GPT-4/GPT-4-LLM、ymcui/Chinese-LLaMA-Alpaca、ymcui/cmrc2018 |
| 多轮对话、句对 | thu-coai/KdConv、CLUEbenchmark/OCNLI |

`extract_corpus.py` 里写明了每个来源在语料根目录下的预期路径。

## 准确率评测

```bash
cmake --build build/engine --target eval_accuracy
./build/engine/eval_accuracy build/clicktype.pkdict <评测集.tsv> qwerty <未命中.tsv>
./build/engine/eval_accuracy build/clicktype.pkdict <评测集.tsv> t9 <未命中.tsv>
```

评测集用 `prepare_eval_set.py` 生成（需要 `pypinyin`）：从外卖评论、酒店评论（SophonPlus/ChineseNlpCorpus）
和 LCQMC 测试集里各抽 2000 个 2–12 字的分句。这些分句不参与训练；外卖和酒店评论整个来源都不参与训练。

整句首选命中率（每句拼音一次打完、不带分隔符）：

| 评测集 | 全键盘 旧→新 | 九键 旧→新 |
| --- | --- | --- |
| 外卖评论（训练未见过的领域） | 38.0% → 60.4% | 19.9% → 42.0% |
| 酒店评论（训练未见过的领域） | 47.8% → 62.5% | 29.7% → 42.2% |
| 搜索问句（训练含同类问句） | 35.9% → 76.2% | 19.7% → 64.0% |

解码器里的三个常数（`kWordPenalty`、`kFuzzyExtraPenalty`、`kTypoExtraPenalty`）是在另外抽的 1500 句开发集上调的。

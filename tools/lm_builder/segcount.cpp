// segcount: 用给定词表对分句做最大概率（一元 Viterbi）分词，并按来源加权统计一元/二元词频。
// 用法: segcount <lexicon.tsv: word\tweight> <out_prefix> <min_bigram_count> <name=weight=path>...
// 输出: <out_prefix>.uni.tsv  word \t count \t follower_total \t follower_types
//       <out_prefix>.bi.tsv   w1 \t w2 \t count        （w1 可为 <s>，表示分句开头）
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

int main(int argc, char** argv) {
    if (argc < 5) { fprintf(stderr, "usage: segcount lexicon out_prefix min_bigram name=weight=path...\n"); return 2; }
    std::vector<std::string> words;
    std::vector<float> logp;
    std::unordered_map<std::string_view, uint32_t> index;
    {
        std::ifstream in(argv[1]);
        std::string line;
        std::vector<double> weights;
        double total = 0;
        while (std::getline(in, line)) {
            const size_t tab = line.find('\t');
            if (tab == std::string::npos) continue;
            words.push_back(line.substr(0, tab));
            weights.push_back(std::max(1e-9, atof(line.c_str() + tab + 1)));
            total += weights.back();
        }
        logp.resize(words.size());
        index.reserve(words.size() * 2);
        for (size_t i = 0; i < words.size(); ++i) {
            logp[i] = static_cast<float>(std::log(weights[i] / total));
            index.emplace(words[i], static_cast<uint32_t>(i));
        }
    }
    const uint32_t V = static_cast<uint32_t>(words.size());
    const uint32_t BOS = V, NONE = UINT32_MAX;
    const double min_bigram = atof(argv[3]);
    constexpr size_t kMaxWordChars = 8;
    constexpr float kUnknownLogp = -24.0f;

    struct Src { std::string name, path; double weight; };
    std::vector<Src> srcs;
    for (int a = 4; a < argc; ++a) {
        std::string s = argv[a];
        const size_t e1 = s.find('='), e2 = s.find('=', e1 + 1);
        srcs.push_back({s.substr(0, e1), s.substr(e2 + 1), atof(s.substr(e1 + 1, e2 - e1 - 1).c_str())});
    }

    // 第一遍只数各来源的词数，用来把来源权重换算成计数倍率
    std::vector<double> uni_all(V + 1, 0.0);
    std::unordered_map<uint64_t, float> bi_all;
    bi_all.reserve(1 << 25);
    std::vector<std::vector<uint32_t>> uni_src(srcs.size());
    std::vector<std::unordered_map<uint64_t, uint32_t>> bi_src(1);
    std::vector<double> tokens(srcs.size(), 0.0);

    std::vector<size_t> off;      // 每个字的字节偏移
    std::vector<float> best;
    std::vector<uint32_t> back_id;
    std::vector<uint16_t> back_len;
    std::vector<uint32_t> seq;

    auto segment = [&](const std::string& s) {
        off.clear();
        for (size_t i = 0; i < s.size();) {
            off.push_back(i);
            const unsigned char c = static_cast<unsigned char>(s[i]);
            i += c < 0x80 ? 1 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4;
        }
        const size_t n = off.size();
        off.push_back(s.size());
        best.assign(n + 1, -1e30f);
        back_id.assign(n + 1, NONE);
        back_len.assign(n + 1, 1);
        best[0] = 0;
        for (size_t i = 0; i < n; ++i) {
            if (best[i] < -1e29f) continue;
            bool single_known = false;
            for (size_t len = 1; len <= kMaxWordChars && i + len <= n; ++len) {
                auto it = index.find(std::string_view(s.data() + off[i], off[i + len] - off[i]));
                if (it == index.end()) continue;
                if (len == 1) single_known = true;
                const float sc = best[i] + logp[it->second];
                if (sc > best[i + len]) { best[i + len] = sc; back_id[i + len] = it->second; back_len[i + len] = static_cast<uint16_t>(len); }
            }
            if (!single_known) {
                const float sc = best[i] + kUnknownLogp;
                if (sc > best[i + 1]) { best[i + 1] = sc; back_id[i + 1] = NONE; back_len[i + 1] = 1; }
            }
        }
        seq.clear();
        for (size_t p = n; p > 0; p -= back_len[p]) seq.push_back(back_id[p]);
        std::reverse(seq.begin(), seq.end());
    };

    for (size_t si = 0; si < srcs.size(); ++si) {
        std::vector<uint32_t> uni(V + 1, 0);
        std::unordered_map<uint64_t, uint32_t> bi;
        bi.reserve(1 << 22);
        std::ifstream in(srcs[si].path);
        std::string line;
        double tok = 0;
        while (std::getline(in, line)) {
            if (line.empty()) continue;
            segment(line);
            uint32_t prev = BOS;
            ++uni[BOS];
            for (uint32_t id : seq) {
                if (id == NONE) { prev = NONE; continue; }   // 词表外的字：打断搭配链
                ++uni[id];
                ++tok;
                if (prev != NONE) ++bi[(static_cast<uint64_t>(prev) << 32) | id];
                prev = id;
            }
        }
        tokens[si] = tok;
        uni_src[si] = std::move(uni);
        // 暂存二元计数到磁盘太慢，直接留在内存里按来源顺序合并
        bi_src.push_back(std::move(bi));
        fprintf(stderr, "[segcount] %-9s %12.0f 词\n", srcs[si].name.c_str(), tok);
    }
    double total_tokens = 0, weight_sum = 0;
    for (size_t si = 0; si < srcs.size(); ++si) { total_tokens += tokens[si]; weight_sum += srcs[si].weight; }
    for (size_t si = 0; si < srcs.size(); ++si) {
        if (tokens[si] <= 0) continue;
        // 倍率 = 目标占比 / 实际占比，封顶 4 倍，避免小语料里的偶然搭配被放大
        const double mult = std::min(4.0, (srcs[si].weight / weight_sum) * total_tokens / tokens[si]);
        fprintf(stderr, "[segcount] %-9s 倍率 %.2f\n", srcs[si].name.c_str(), mult);
        for (uint32_t i = 0; i <= V; ++i) uni_all[i] += mult * uni_src[si][i];
        for (const auto& kv : bi_src[si + 1]) bi_all[kv.first] += static_cast<float>(mult * kv.second);
        std::unordered_map<uint64_t, uint32_t>().swap(bi_src[si + 1]);
    }

    std::vector<double> foll_total(V + 1, 0.0);
    std::vector<uint32_t> foll_types(V + 1, 0);
    for (const auto& kv : bi_all) {
        const uint32_t p = static_cast<uint32_t>(kv.first >> 32);
        foll_total[p] += kv.second;
        ++foll_types[p];
    }
    const std::string prefix = argv[2];
    {
        FILE* f = fopen((prefix + ".uni.tsv").c_str(), "w");
        for (uint32_t i = 0; i <= V; ++i) {
            if (uni_all[i] <= 0) continue;
            fprintf(f, "%s\t%.3f\t%.3f\t%u\n", i == BOS ? "<s>" : words[i].c_str(), uni_all[i], foll_total[i], foll_types[i]);
        }
        fclose(f);
    }
    {
        FILE* f = fopen((prefix + ".bi.tsv").c_str(), "w");
        size_t kept = 0;
        for (const auto& kv : bi_all) {
            if (kv.second < min_bigram) continue;
            const uint32_t p = static_cast<uint32_t>(kv.first >> 32), q = static_cast<uint32_t>(kv.first);
            fprintf(f, "%s\t%s\t%.3f\n", p == BOS ? "<s>" : words[p].c_str(), words[q].c_str(), kv.second);
            ++kept;
        }
        fclose(f);
        fprintf(stderr, "[segcount] 二元组 %zu 种，写出 %zu 种（计数 ≥ %.1f）\n", bi_all.size(), kept, min_bigram);
    }
    return 0;
}

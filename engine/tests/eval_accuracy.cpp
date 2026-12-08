#include "purekey_engine.h"
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>
// 真实语句准确率评测：把每句的拼音（九键则为数字）一次打完，统计首选/前五命中率、逐字正确率，
// 以及"只看前 5 个候选、逐段选词"能否打出原句。评测集每行：汉字分句 \t 空格分隔的拼音。
// 用法: eval_accuracy <clicktype.pkdict> <评测集.tsv> qwerty|t9 <未命中样本输出.tsv>
static std::vector<std::string> chars(const std::string& s) {
    std::vector<std::string> v;
    for (size_t i = 0; i < s.size();) {
        unsigned char c = s[i]; size_t n = c < 0x80 ? 1 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4;
        v.push_back(s.substr(i, n)); i += n;
    }
    return v;
}
static size_t lcs(const std::vector<std::string>& a, const std::vector<std::string>& b) {
    std::vector<std::vector<size_t>> d(a.size() + 1, std::vector<size_t>(b.size() + 1, 0));
    for (size_t i = 1; i <= a.size(); ++i) for (size_t j = 1; j <= b.size(); ++j)
        d[i][j] = a[i-1] == b[j-1] ? d[i-1][j-1] + 1 : std::max(d[i-1][j], d[i][j-1]);
    return d[a.size()][b.size()];
}
static char t9(char c) { static const char* m = "22233344455566677778889999"; return m[c - 'a']; }
struct Cand { std::string word; bool pred; };
static std::vector<Cand> cands(PKEngine* e) {
    std::vector<Cand> v; size_t n = pk_engine_candidate_count(e);
    for (size_t i = 0; i < n; ++i) { PKCandidateOut c; if (pk_engine_get_candidate(e, i, &c)) v.push_back({c.word, c.is_prediction != 0}); }
    return v;
}
// 逐段选词：每次在前 limit 个候选里挑"是剩余目标前缀"的最长候选。返回选词次数，0 表示打不出来。
static int interactive(PKEngine* e, const std::string& keys, const std::string& target, size_t limit) {
    pk_engine_reset(e); pk_engine_set_context(e, "");
    for (char k : keys) pk_engine_push_key(e, k, -1, -1, .1f, .333f);
    std::string rest = target; int picks = 0;
    while (!rest.empty()) {
        auto v = cands(e); size_t best = SIZE_MAX, bestLen = 0;
        for (size_t i = 0; i < v.size() && i < limit; ++i) {
            if (v[i].pred) continue;
            const std::string& w = v[i].word;
            if (!w.empty() && w.size() > bestLen && rest.compare(0, w.size(), w) == 0) { best = i; bestLen = w.size(); }
        }
        if (best == SIZE_MAX) return 0;
        char buf[256]; pk_engine_select_candidate(e, best, buf, sizeof buf);
        rest.erase(0, bestLen); ++picks;
        if (picks > 32) return 0;
    }
    return picks;
}
int main(int argc, char** argv) {
    if (argc < 5) { fprintf(stderr, "usage: eval_accuracy dict eval.tsv qwerty|t9 misses.tsv\n"); return 2; }
    const bool isT9 = std::string(argv[3]) == "t9";
    PKEngine* e = pk_engine_create();
    if (!pk_engine_open_mmap(e, argv[1], false)) { fprintf(stderr, "open failed\n"); return 1; }
    pk_engine_set_learning_enabled(e, false);
    pk_engine_set_t9(e, isT9);
    std::ifstream in(argv[2]); std::ofstream fail(argv[4]); std::string line;
    size_t n = 0, top1 = 0, top3 = 0, top5 = 0, anyc = 0, chTot = 0, chOk = 0, keysTot = 0;
    size_t ok5 = 0, picks5 = 0, okAll = 0, picksAll = 0, charsOk5 = 0;
    size_t byLenN[4] = {0}, byLenTop1[4] = {0};
    double ms = 0, worst = 0;
    while (std::getline(in, line)) {
        size_t tab = line.find('\t'); if (tab == std::string::npos) continue;
        std::string target = line.substr(0, tab), py = line.substr(tab + 1), keys;
        for (char c : py) if (c >= 'a' && c <= 'z') keys += isT9 ? t9(c) : c;
        pk_engine_reset(e); pk_engine_set_context(e, "");
        for (char k : keys) {
            auto t0 = std::chrono::steady_clock::now();
            pk_engine_push_key(e, k, -1, -1, .1f, .333f);
            double d = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
            ms += d; worst = std::max(worst, d);
        }
        keysTot += keys.size();
        auto v = cands(e); auto tc = chars(target);
        size_t rank = SIZE_MAX;
        for (size_t i = 0; i < v.size(); ++i) if (v[i].word == target) { rank = i; break; }
        ++n; top1 += rank < 1; top3 += rank < 3; top5 += rank < 5; anyc += rank != SIZE_MAX;
        size_t b = tc.size() <= 2 ? 0 : tc.size() <= 4 ? 1 : tc.size() <= 7 ? 2 : 3;
        ++byLenN[b]; byLenTop1[b] += rank < 1;
        chTot += tc.size();
        if (!v.empty()) chOk += std::min(lcs(tc, chars(v[0].word)), tc.size());
        if (rank != 0) fail << target << '\t' << py << '\t' << (v.empty() ? "(无候选)" : v[0].word) << '\t' << (rank == SIZE_MAX ? -1 : (long)rank + 1) << '\n';
        int p5 = interactive(e, keys, target, 5); if (p5) { ++ok5; picks5 += p5; charsOk5 += tc.size(); }
        int pa = interactive(e, keys, target, 1000); if (pa) { ++okAll; picksAll += pa; }
    }
    auto pct = [&](size_t a, size_t b) { return b ? 100.0 * a / b : 0.0; };
    printf("%s\t%s\tn=%zu\ttop1=%.1f\ttop3=%.1f\ttop5=%.1f\tany=%.1f\tchar=%.1f\t"
           "len2=%.1f(%zu)\tlen3-4=%.1f(%zu)\tlen5-7=%.1f(%zu)\tlen8+=%.1f(%zu)\t"
           "seg5_ok=%.1f\tseg5_picks=%.2f\tseg5_chars_per_pick=%.2f\tsegAll_ok=%.1f\tsegAll_picks=%.2f\tms/key=%.2f\tworst=%.1f\n",
           argv[2], argv[3], n, pct(top1, n), pct(top3, n), pct(top5, n), pct(anyc, n), pct(chOk, chTot),
           pct(byLenTop1[0], byLenN[0]), byLenN[0], pct(byLenTop1[1], byLenN[1]), byLenN[1],
           pct(byLenTop1[2], byLenN[2]), byLenN[2], pct(byLenTop1[3], byLenN[3]), byLenN[3],
           pct(ok5, n), ok5 ? (double)picks5 / ok5 : 0, picks5 ? (double)charsOk5 / picks5 : 0,
           pct(okAll, n), okAll ? (double)picksAll / okAll : 0, keysTot ? ms / keysTot : 0, worst);
    pk_engine_destroy(e);
}

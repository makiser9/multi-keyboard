#include "purekey_engine.h"
#include "spelling_algebra.hpp"

#include <cassert>
#include <cstdio>
#include <cstring>
#include <string>
#include <unistd.h>
#include <vector>

namespace {

void type_sequence(PKEngine* eng, const char* seq) {
    for (const char* p = seq; *p; ++p) {
        pk_engine_push_key(eng, *p, -1.0f, -1.0f, 0.1f, 0.333f);
    }
}

std::vector<std::string> collect_words(PKEngine* eng) {
    std::vector<std::string> out;
    const size_t n = pk_engine_candidate_count(eng);
    for (size_t i = 0; i < n; ++i) {
        PKCandidateOut c{};
        if (pk_engine_get_candidate(eng, i, &c)) {
            out.emplace_back(c.word);
        }
    }
    return out;
}

bool contains_word(const std::vector<std::string>& vec, const char* target) {
    for (const auto& w : vec) {
        if (w == target) return true;
    }
    return false;
}

} // namespace

int main(int argc, char** argv) {
    const char* dict_path = (argc > 1) ? argv[1] : "build/clicktype.pkdict";
    const std::string wal_path = "/tmp/clicktype_test_user.wal";
    ::unlink(wal_path.c_str());

    PKEngine* eng = pk_engine_create();
    assert(eng != nullptr);
    assert(pk_engine_open_mmap(eng, dict_path, true));
    assert(pk_engine_open_user_store(eng, wal_path.c_str()));

    PKEngineStats st{};
    pk_engine_get_stats(eng, &st);
    std::printf("[test_engine] Loaded %s (%.2f MB mmap, %u states, %u words, %u bigrams)\n",
                dict_path, st.mapped_dict_bytes / (1024.0 * 1024.0),
                st.trie_states, st.word_count, st.bigram_count);

    // 1. Ambiguity resolution: `xian` -> 先 & 西安; `xi'an` -> 西安 #1; context `去` + `xian` -> 西安 #1; `fangan` -> 方案 & 反感
    type_sequence(eng, "xian");
    auto c_xian = collect_words(eng);
    assert(!c_xian.empty() && contains_word(c_xian, "先") && contains_word(c_xian, "西安"));
    std::printf("  [PASS] xian -> [#1=%s, #2=%s] (contains 先 & 西安)\n", c_xian[0].c_str(), c_xian[1].c_str());
    pk_engine_reset(eng);

    type_sequence(eng, "xi'an");
    auto c_xian_apo = collect_words(eng);
    assert(!c_xian_apo.empty() && c_xian_apo[0] == "西安");
    std::printf("  [PASS] xi'an -> #1=%s\n", c_xian_apo[0].c_str());
    pk_engine_reset(eng);

    pk_engine_set_context(eng, "去");
    type_sequence(eng, "xian");
    auto c_qu_xian = collect_words(eng);
    assert(!c_qu_xian.empty() && c_qu_xian[0] == "西安");
    std::printf("  [PASS] context('去') + xian -> #1=%s\n", c_qu_xian[0].c_str());
    pk_engine_reset(eng);
    pk_engine_set_context(eng, "");

    type_sequence(eng, "fangan");
    auto c_fangan = collect_words(eng);
    assert(contains_word(c_fangan, "方案") && contains_word(c_fangan, "反感"));
    std::printf("  [PASS] fangan -> covers 方案 & 反感 (#1=%s)\n", c_fangan[0].c_str());
    pk_engine_reset(eng);

    // 2. Long sentence & Partial Commit: `jintianwanshangchishenme`
    type_sequence(eng, "jintianwanshangchishenme");
    auto c_long = collect_words(eng);
    assert(c_long.size() >= 2);
    assert(c_long[0] == "今天晚上吃什么");
    assert(c_long[1] == "今天晚上"); // #2 is the first word of the best path

    char committed[96]{};
    pk_engine_select_candidate(eng, 1, committed, sizeof(committed)); // Partial commit #2
    assert(std::string(committed) == "今天晚上");
    assert(std::string(pk_engine_raw_pinyin(eng)) == "chishenme");
    auto c_rem = collect_words(eng);
    assert(!c_rem.empty() && c_rem[0] == "吃什么");
    std::printf("  [PASS] Partial Commit: jintianwanshangchishenme -> selected '%s', remaining '%s' -> #1='%s'\n",
                committed, pk_engine_raw_pinyin(eng), c_rem[0].c_str());
    pk_engine_reset(eng);
    pk_engine_set_context(eng, "");

    // 3. 2D Gaussian spatial typo (`nihso` -> 你好, `pengyiu` -> 朋友 + explicit sloppy touch test), Fuzzy (`zongwen` -> 中文), Modeless EN (`offline`, `ios`, `clicktype`)
    type_sequence(eng, "nihso");
    auto c_nihso = collect_words(eng);
    assert(!c_nihso.empty() && c_nihso[0] == "你好");
    pk_engine_reset(eng);

    type_sequence(eng, "pengyiu");
    auto c_sujisn = collect_words(eng);
    assert(!c_sujisn.empty() && c_sujisn[0] == "朋友");
    pk_engine_reset(eng);

    // Real UITouch boundary test: pressing 's' at coordinates slightly shifted toward 'a' (x=0.145, y=0.50)
    {
        float nx = 0, ny = 0;
        purekey::SpellingAlgebra::key_center('n', nx, ny); pk_engine_push_key(eng, 'n', nx, ny, 0.1f, 0.333f);
        purekey::SpellingAlgebra::key_center('i', nx, ny); pk_engine_push_key(eng, 'i', nx, ny, 0.1f, 0.333f);
        purekey::SpellingAlgebra::key_center('h', nx, ny); pk_engine_push_key(eng, 'h', nx, ny, 0.1f, 0.333f);
        // Sloppy touch between 'a' (0.10) and 's' (0.20) landing on 's' key border at x=0.155
        pk_engine_push_key(eng, 's', 0.155f, 0.50f, 0.1f, 0.333f);
        purekey::SpellingAlgebra::key_center('o', nx, ny); pk_engine_push_key(eng, 'o', nx, ny, 0.1f, 0.333f);
        auto c_touch = collect_words(eng);
        assert(!c_touch.empty() && c_touch[0] == "你好");
        pk_engine_reset(eng);
    }

    // Fuzzy pinyin is opt-in (z/zh, c/ch, s/sh, n/l, front/back nasals)
    pk_engine_set_fuzzy(eng, true);
    type_sequence(eng, "zongwen");
    auto c_zongwen = collect_words(eng);
    assert(!c_zongwen.empty() && c_zongwen[0] == "中文");
    pk_engine_reset(eng);
    pk_engine_set_fuzzy(eng, false);

    // Exact spelling must beat neighbour-key correction and fuzzy variants: `meisong` is 没送, not 没动
    type_sequence(eng, "meisong");
    auto c_meisong = collect_words(eng);
    assert(!c_meisong.empty() && c_meisong[0] == "没送");
    pk_engine_reset(eng);
    type_sequence(eng, "ludan");
    auto c_doujiang = collect_words(eng);
    assert(!c_doujiang.empty() && c_doujiang[0] == "卤蛋");
    pk_engine_reset(eng);

    type_sequence(eng, "offline");
    auto c_offline = collect_words(eng);
    assert(!c_offline.empty() && c_offline[0] == "offline");
    pk_engine_reset(eng);

    type_sequence(eng, "ios");
    auto c_ios = collect_words(eng);
    assert(!c_ios.empty() && c_ios[0] == "iOS");
    pk_engine_reset(eng);

    type_sequence(eng, "clicktype");
    auto c_ct = collect_words(eng);
    assert(!c_ct.empty() && c_ct[0] == "ClickType");
    std::printf("  [PASS] Spatial/Fuzzy/ModelessEN: nihso->%s, pengyiu->%s, zongwen->%s, offline->%s, ios->%s, clicktype->%s\n",
                c_nihso[0].c_str(), c_sujisn[0].c_str(), c_zongwen[0].c_str(), c_offline[0].c_str(), c_ios[0].c_str(), c_ct[0].c_str());
    pk_engine_reset(eng);

    // 4. Xiaohe Shuangpin zero-bloat decoding (`pgyz` -> 朋友, `jbtmwjuhiiufme` -> 今天晚上吃什么)
    pk_engine_set_shuangpin(eng, true);
    type_sequence(eng, "pgyz");
    auto c_sp1 = collect_words(eng);
    assert(!c_sp1.empty() && c_sp1[0] == "朋友");
    pk_engine_reset(eng);

    type_sequence(eng, "jbtmwjuhiiufme");
    auto c_sp2 = collect_words(eng);
    assert(!c_sp2.empty() && c_sp2[0] == "今天晚上吃什么");
    std::printf("  [PASS] Xiaohe Shuangpin: pgyz->%s, jbtmwjuhiiufme->%s\n", c_sp1[0].c_str(), c_sp2[0].c_str());
    pk_engine_set_shuangpin(eng, false);
    pk_engine_reset(eng);

    // 4b. Lone initials complete to frequent characters (`w` -> 我)
    type_sequence(eng, "w");
    auto c_w = collect_words(eng);
    assert(!c_w.empty() && c_w[0] == "我");
    pk_engine_reset(eng);
    std::printf("  [PASS] Initial completion: w->%s\n", c_w[0].c_str());

    // 4c. Nine-key (T9) decoding, syllable options, locking and partial commit
    pk_engine_set_t9(eng, true);
    auto t9_top = [&](const char* digits) {
        pk_engine_reset(eng);
        type_sequence(eng, digits);
        auto words = collect_words(eng);
        return words.empty() ? std::string() : words[0];
    };
    assert(t9_top("64426") == "你好");
    assert(t9_top("5468426") == "今天");
    assert(t9_top("94664486") == "中国");
    assert(t9_top("546842692674264244743663") == "今天晚上吃什么");
    assert(t9_top("96") == "我");

    // Ignored keys: letters in T9 mode, a leading separator, doubled separators
    pk_engine_reset(eng);
    type_sequence(eng, "'a9''6");
    assert(std::string(pk_engine_raw_pinyin(eng)) == "9'6");

    // Options for 96: longest first, then every letter of the first key
    pk_engine_reset(eng);
    type_sequence(eng, "96");
    std::vector<std::string> opts;
    for (size_t i = 0; i < pk_engine_t9_option_count(eng); ++i) opts.emplace_back(pk_engine_t9_option(eng, i));
    assert(opts.size() >= 6 && opts[0] == "wo" && opts[1] == "yo");
    assert(contains_word(opts, "w") && contains_word(opts, "z"));

    // Lock "x" for 9426 -> only x-initial readings remain; backspace unlocks before deleting
    pk_engine_reset(eng);
    type_sequence(eng, "9426");
    size_t x_idx = 0;
    for (size_t i = 0; i < pk_engine_t9_option_count(eng); ++i) {
        if (std::string(pk_engine_t9_option(eng, i)) == "xian") x_idx = i;
    }
    assert(std::string(pk_engine_t9_option(eng, x_idx)) == "xian");
    assert(pk_engine_t9_select_option(eng, x_idx));
    assert(std::string(pk_engine_raw_pinyin(eng)) == "xian");
    assert(pk_engine_t9_option_count(eng) == 0);
    auto c_locked = collect_words(eng);
    assert(!c_locked.empty() && contains_word(c_locked, "先") && !contains_word(c_locked, "小"));
    assert(pk_engine_backspace(eng));
    assert(std::string(pk_engine_raw_pinyin(eng)) == "9426");

    // Locking a syllable mid-input inserts a separator: 96|43 -> wo'43 -> 我和 ranks first
    pk_engine_reset(eng);
    type_sequence(eng, "9643");
    assert(pk_engine_t9_select_option(eng, 0));
    assert(std::string(pk_engine_raw_pinyin(eng)) == "wo'43");
    auto c_wohe = collect_words(eng);
    assert(!c_wohe.empty() && c_wohe[0].rfind("我", 0) == 0);
    assert(pk_engine_backspace(eng)); // pops '3' (not part of the lock)
    assert(std::string(pk_engine_raw_pinyin(eng)) == "wo'4");
    assert(pk_engine_backspace(eng));
    assert(pk_engine_backspace(eng)); // trailing auto separator belongs to the lock -> unlock
    assert(std::string(pk_engine_raw_pinyin(eng)) == "96");

    // Partial commit keeps key origins aligned: pick 今天晚上 from the long sentence
    pk_engine_reset(eng);
    type_sequence(eng, "546842692674264244743663");
    size_t jt_idx = 99;
    for (size_t i = 0; i < pk_engine_candidate_count(eng); ++i) {
        PKCandidateOut c{};
        pk_engine_get_candidate(eng, i, &c);
        if (std::string(c.word) == "今天晚上") { jt_idx = i; break; }
    }
    assert(jt_idx != 99);
    char t9buf[128]{};
    pk_engine_select_candidate(eng, jt_idx, t9buf, sizeof(t9buf));
    assert(std::string(t9buf) == "今天晚上");
    assert(std::string(pk_engine_raw_pinyin(eng)) == "244743663");
    auto c_rest = collect_words(eng);
    assert(!c_rest.empty() && c_rest[0] == "吃什么");
    assert(pk_engine_t9_select_option(eng, 0)); // lock "chi" on the remainder
    assert(std::string(pk_engine_raw_pinyin(eng)).rfind("chi'", 0) == 0);
    while (pk_engine_backspace(eng)) {}
    assert(std::string(pk_engine_raw_pinyin(eng)).empty());

    pk_engine_set_t9(eng, false);
    pk_engine_reset(eng);
    std::printf("  [PASS] Nine-key: 64426->你好, 5468426->今天, 94664486->中国, long sentence, options, lock/unlock, partial commit\n");

    // 5. Local WAL User Frequency Learning + TSV Import/Export
    const size_t imp_n = pk_engine_import_tsv(eng, "纯端侧推理\tchunduance\t1600\n");
    assert(imp_n == 1);
    type_sequence(eng, "chunduance");
    auto c_cust = collect_words(eng);
    assert(!c_cust.empty() && c_cust[0] == "纯端侧推理");
    pk_engine_reset(eng);

    char exp_buf[2048]{};
    pk_engine_export_tsv(eng, exp_buf, sizeof(exp_buf));
    assert(std::strstr(exp_buf, "纯端侧推理\tchunduance") != nullptr);
    std::printf("  [PASS] User WAL & TSV Import/Export verified\n");

    pk_engine_destroy(eng);
    ::unlink(wal_path.c_str());
    std::printf("====================================================\n");
    std::printf("Phase 3 C++17 Zero-Copy Engine: ALL UNIT TESTS PASSED\n");
    std::printf("====================================================\n");
    return 0;
}

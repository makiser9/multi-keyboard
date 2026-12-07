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
    assert(c_long[1] == "今天");

    char committed[96]{};
    pk_engine_select_candidate(eng, 1, committed, sizeof(committed)); // Partial commit #2 ("今天")
    assert(std::string(committed) == "今天");
    assert(std::string(pk_engine_raw_pinyin(eng)) == "wanshangchishenme");
    auto c_rem = collect_words(eng);
    assert(!c_rem.empty() && c_rem[0] == "晚上吃什么");
    std::printf("  [PASS] Partial Commit: jintianwanshangchishenme -> selected '%s', remaining '%s' -> #1='%s'\n",
                committed, pk_engine_raw_pinyin(eng), c_rem[0].c_str());
    pk_engine_reset(eng);
    pk_engine_set_context(eng, "");

    // 3. 2D Gaussian spatial typo (`nihso` -> 你好, `sujisn` -> 素键 + explicit sloppy touch test), Fuzzy (`zongwen` -> 中文), Modeless EN (`offline`, `ios`, `clicktype`)
    type_sequence(eng, "nihso");
    auto c_nihso = collect_words(eng);
    assert(!c_nihso.empty() && c_nihso[0] == "你好");
    pk_engine_reset(eng);

    type_sequence(eng, "sujisn");
    auto c_sujisn = collect_words(eng);
    assert(!c_sujisn.empty() && c_sujisn[0] == "素键");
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

    type_sequence(eng, "zongwen");
    auto c_zongwen = collect_words(eng);
    assert(!c_zongwen.empty() && c_zongwen[0] == "中文");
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
    std::printf("  [PASS] Spatial/Fuzzy/ModelessEN: nihso->%s, sujisn->%s, zongwen->%s, offline->%s, ios->%s, clicktype->%s\n",
                c_nihso[0].c_str(), c_sujisn[0].c_str(), c_zongwen[0].c_str(), c_offline[0].c_str(), c_ios[0].c_str(), c_ct[0].c_str());
    pk_engine_reset(eng);

    // 4. Xiaohe Shuangpin zero-bloat decoding (`sujm` -> 素键, `jbtmwjuhiiufme` -> 今天晚上吃什么)
    pk_engine_set_shuangpin(eng, true);
    type_sequence(eng, "sujm");
    auto c_sp1 = collect_words(eng);
    assert(!c_sp1.empty() && c_sp1[0] == "素键");
    pk_engine_reset(eng);

    type_sequence(eng, "jbtmwjuhiiufme");
    auto c_sp2 = collect_words(eng);
    assert(!c_sp2.empty() && c_sp2[0] == "今天晚上吃什么");
    std::printf("  [PASS] Xiaohe Shuangpin: sujm->%s, jbtmwjuhiiufme->%s\n", c_sp1[0].c_str(), c_sp2[0].c_str());
    pk_engine_set_shuangpin(eng, false);
    pk_engine_reset(eng);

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

    // 6. WeChat IME Spec T9 9-key Dynamic Resegmentation & Left Syllable Filter List
    pk_engine_set_t9(eng, true);

    // 6a. Single digit `5` (JKL) -> non-empty candidates & l/j/k syllable filter (matches spec S1: 按 5 出 'l')
    type_sequence(eng, "5");
    auto c_t9_5 = collect_words(eng);
    assert(!c_t9_5.empty());
    assert(pk_engine_t9_syllable_count(eng) == 3);
    assert(std::string(pk_engine_get_t9_syllable(eng, 0)) == "l");
    assert(pk_engine_backspace(eng));
    assert(pk_engine_t9_syllable_count(eng) == 0);

    // 6b. `93` -> preedit `ye`, top candidate `也`, syllable filter `["ye","ze","w","x"]`
    type_sequence(eng, "93");
    auto c_t9_93 = collect_words(eng);
    assert(!c_t9_93.empty() && c_t9_93[0] == "也" && contains_word(c_t9_93, "we"));
    assert(pk_engine_t9_syllable_count(eng) == 4);
    assert(std::string(pk_engine_get_t9_syllable(eng, 0)) == "ye");
    assert(std::string(pk_engine_get_t9_syllable(eng, 1)) == "ze");
    assert(std::string(pk_engine_get_t9_syllable(eng, 2)) == "w");
    assert(std::string(pk_engine_get_t9_syllable(eng, 3)) == "x");

    // 6c. Continue `4` (`934`) -> first syllable dynamically resegments from `ye` to `wei`!
    type_sequence(eng, "4");
    assert(pk_engine_t9_syllable_count(eng) >= 4);
    assert(std::string(pk_engine_get_t9_syllable(eng, 0)) == "wei");
    assert(std::string(pk_engine_get_t9_syllable(eng, 1)) == "zei");
    assert(std::string(pk_engine_get_t9_syllable(eng, 2)) == "ye");
    assert(std::string(pk_engine_get_t9_syllable(eng, 3)) == "ze");

    // 6d. Continue `946` (`934946`) -> `wei'xin` -> `微信`, `威信`, `违心`, `唯心`
    type_sequence(eng, "946");
    auto c_t9_wx = collect_words(eng);
    assert(!c_t9_wx.empty() && c_t9_wx[0] == "微信");
    assert(contains_word(c_t9_wx, "违心") && contains_word(c_t9_wx, "威信") && contains_word(c_t9_wx, "唯心"));

    // 6e. Continue `7487832` (`9349467487832`) -> `wei'xin'shu'ru'fa` -> #1 `微信输入法`
    type_sequence(eng, "7487832");
    auto c_t9_wxsrf = collect_words(eng);
    assert(!c_t9_wxsrf.empty() && c_t9_wxsrf[0] == "微信输入法");
    assert(std::string(pk_engine_segmented_pinyin(eng)) == "wei'xin'shu'ru'fa");
    std::printf("  [PASS] T9 Dynamic Resegmentation: 93->%s (ye), 934946->%s, 9349467487832->%s (%s)\n",
                c_t9_93[0].c_str(), c_t9_wx[0].c_str(), c_t9_wxsrf[0].c_str(), pk_engine_segmented_pinyin(eng));
    pk_engine_reset(eng);

    // 6f. `486` -> syllable filter `["gun","guo","hun","huo",...]` + manual filter lock test
    type_sequence(eng, "486");
    assert(pk_engine_t9_syllable_count(eng) >= 4);
    int hun_idx = -1;
    for (size_t i = 0; i < pk_engine_t9_syllable_count(eng); ++i) {
        if (std::string(pk_engine_get_t9_syllable(eng, i)) == "hun") hun_idx = static_cast<int>(i);
    }
    assert(hun_idx >= 0);
    assert(pk_engine_select_t9_syllable(eng, static_cast<size_t>(hun_idx)));
    assert(pk_engine_selected_t9_syllable_index(eng) == hun_idx);
    assert(std::string(pk_engine_segmented_pinyin(eng)) == "hun");
    std::printf("  [PASS] T9 Syllable Filter Lock: 486 locked 'hun' -> #1=%s\n", collect_words(eng)[0].c_str());
    pk_engine_set_t9(eng, false);
    pk_engine_reset(eng);

    // 7. Multi-Disciplinary Academic Terminology (>18 letters), Abbreviations, Incomplete-Tail Sentence & Literature Self-Learning
    for (const auto& [py_in, expected] : std::vector<std::pair<const char*, const char*>>{
        {"lingkaobeineicunyingshe", "零拷贝内存映射"},
        {"juanjishenjingwangluo", "卷积神经网络"},
        {"jjsjwl", "卷积神经网络"},
        {"dayuyanmoxing", "大语言模型"},
        {"dyymx", "大语言模型"},
        {"hecigongzhen", "核磁共振"},
        {"zichanfuzhaibiao", "资产负债表"},
        {"zhishichanquan", "知识产权"},
        {"liangzilixue", "量子力学"},
        {"transformer", "Transformer"},
        {"crispr", "CRISPR"},
    }) {
        type_sequence(eng, py_in);
        auto cands = collect_words(eng);
        assert(!cands.empty() && cands[0] == expected);
        pk_engine_reset(eng);
    }

    // Trailing incomplete-syllable whole-sentence decoding (`jintianwansh` -> `今天晚上`)
    type_sequence(eng, "jintianwansh");
    auto c_incomp = collect_words(eng);
    assert(!c_incomp.empty() && contains_word(c_incomp, "今天晚上"));
    pk_engine_reset(eng);

    // Multi-char suffix context resolution (`"我们去"` -> resolves suffix `"去"` + `xian` -> `#1=西安`)
    pk_engine_set_context(eng, "我们去");
    type_sequence(eng, "xian");
    auto c_ctx_suf = collect_words(eng);
    assert(!c_ctx_suf.empty() && c_ctx_suf[0] == "西安");
    pk_engine_reset(eng);
    pk_engine_set_context(eng, "");

    // Pure-offline academic literature self-learning (`pk_engine_learn_text`)
    const char* abstract_txt =
        "本文提出了超导拓扑量子阱架构。实验结果表明，超导拓扑量子阱在极低温退相干抑制中显著优于基线模型。";
    const size_t learned_n = pk_engine_learn_text(eng, abstract_txt);
    assert(learned_n >= 3);

    type_sequence(eng, "chaodaotuopuliangzijing");
    auto c_lit = collect_words(eng);
    assert(!c_lit.empty() && c_lit[0] == "超导拓扑量子阱");
    pk_engine_reset(eng);

    type_sequence(eng, "cdtplzj");
    auto c_lit_abbr = collect_words(eng);
    assert(!c_lit_abbr.empty() && c_lit_abbr[0] == "超导拓扑量子阱");
    pk_engine_reset(eng);
    std::printf("  [PASS] Multi-Domain Terms, >18-char DAG, Incomplete-Tail & Literature Self-Learning (%zu terms)\n", learned_n);

    pk_engine_destroy(eng);
    ::unlink(wal_path.c_str());
    std::printf("====================================================\n");
    std::printf("Phase 3 C++17 Zero-Copy Engine: ALL UNIT TESTS PASSED\n");
    std::printf("====================================================\n");
    return 0;
}

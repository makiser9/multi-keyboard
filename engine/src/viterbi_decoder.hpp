#pragma once

#include "mmap_dict.hpp"
#include "purekey_engine.h"
#include "spelling_algebra.hpp"
#include "user_learning.hpp"

#include <string>
#include <string_view>
#include <vector>

namespace purekey {

class ViterbiDecoder {
public:
    static constexpr size_t kBeamWidth = 8;
    // 以下三个常数在真实语句开发集上调得（见 tools/lm_builder/README.md）
    static constexpr float kWordPenalty = -1.0f;        // 每多切一个词的代价，略偏向长词
    static constexpr float kFuzzyExtraPenalty = -2.0f;  // 模糊音不该盖过精确拼写
    static constexpr float kTypoExtraPenalty = -3.0f;   // 邻键纠错同理：只在原拼写讲不通时才胜出

    ViterbiDecoder() = default;

    bool open_mmap(const char* pkdict_path, bool verify_crc);
    bool open_user_store(const char* wal_path);

    void set_shuangpin(bool enabled);
    void set_fuzzy(bool enabled);
    void set_learning_enabled(bool enabled);
    void set_context(std::string_view prev_word_utf8);

    // 九键（T9）：raw_keys_ 中 '2'..'9' 为待定数字键，a..z 为已锁定字母，'\'' 为分词符
    void set_t9(bool enabled);
    bool t9_enabled() const noexcept { return t9_enabled_; }
    size_t t9_option_count() const noexcept { return t9_options_.size(); }
    const char* t9_option(size_t index) const noexcept;
    bool select_t9_option(size_t index);

    void push_key(char key, float norm_x, float norm_y, float key_w, float key_h);
    bool backspace();
    void reset();

    size_t candidate_count() const noexcept { return candidates_.size(); }
    bool get_candidate(size_t index, PKCandidateOut& out) const noexcept;
    const char* segmented_pinyin() const noexcept { return segmented_preview_.c_str(); }
    const char* raw_pinyin() const noexcept { return raw_keys_.c_str(); }

    size_t select_candidate(size_t index, char* committed_buf, size_t buf_cap);

    size_t import_tsv(std::string_view tsv_utf8);
    std::string export_tsv() const;
    void clear_user_dict();
    void fill_stats(PKEngineStats& out_stats) const noexcept;

private:
    struct DagEdge {
        uint16_t to = 0;
        int32_t word_id = -1;
        std::string word;
        std::string syll;
        std::string raw_key;
        float lm_logp = 0.0f; // 一元对数概率；有二元搭配时由 ln P(词|前词) 取代
        float score = 0.0f;   // 语言模型之外的加减分（键数、纠错惩罚、用户调频）
        bool is_sep = false;
        bool is_english = false;
    };

    struct KeyOrigin {
        char digit = 0;       // 九键原始数字（'2'..'9'）；全拼字母或分词符为 0
        int16_t lock = -1;    // 所属锁定音节编号；-1 表示未锁定
        bool auto_sep = false; // 锁定音节后自动插入的分词符
    };

    struct T9Option {
        std::string text;
        bool is_syllable = false;
    };

    void redecode();
    void populate_next_word_predictions();
    void rebuild_t9_options();
    void unlock_t9(int16_t lock_id);
    // 以声母/不完整音节开头的高频单字补全（如 w -> 我、为、问）
    void collect_initial_completions(std::string_view prefix, size_t limit,
                                     std::vector<const PKPosting*>& out) const;
    bool is_single_char_syllable(std::string_view letters, float* best_logp) const;

    MMapDict dict_;
    SpellingAlgebra algebra_;
    UserLearningStore user_store_;

    bool shuangpin_enabled_ = false;
    bool fuzzy_enabled_ = false; // 模糊音默认关闭，由用户在设置里打开

    std::string raw_keys_;
    std::vector<TouchKeySample> touches_;
    std::vector<KeyOrigin> origins_;

    bool t9_enabled_ = false;
    int16_t next_lock_id_ = 0;
    std::vector<T9Option> t9_options_;

    std::string last_committed_word_;
    int32_t last_committed_wid_ = -1;

    std::string segmented_preview_;
    std::vector<PKCandidateOut> candidates_;
};

} // namespace purekey

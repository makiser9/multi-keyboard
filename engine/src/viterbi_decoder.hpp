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

    ViterbiDecoder() = default;

    bool open_mmap(const char* pkdict_path, bool verify_crc);
    bool open_user_store(const char* wal_path);

    void set_shuangpin(bool enabled);
    void set_fuzzy(bool enabled);
    void set_learning_enabled(bool enabled);
    void set_context(std::string_view prev_word_utf8);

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
        float score = 0.0f;
        bool is_sep = false;
        bool is_english = false;
    };

    void redecode();
    void populate_next_word_predictions();

    MMapDict dict_;
    SpellingAlgebra algebra_;
    UserLearningStore user_store_;

    bool shuangpin_enabled_ = false;
    bool fuzzy_enabled_ = true;

    std::string raw_keys_;
    std::vector<TouchKeySample> touches_;

    std::string last_committed_word_;
    int32_t last_committed_wid_ = -1;

    std::string segmented_preview_;
    std::vector<PKCandidateOut> candidates_;
};

} // namespace purekey

#pragma once

#include <cstdint>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace purekey {

struct UserCustomEntry {
    std::string word;
    std::string pinyin;
    uint32_t freq = 1000;
};

class UserLearningStore {
public:
    static constexpr float kDecayLambda = 0.06f;

    UserLearningStore() = default;
    ~UserLearningStore();

    bool open_wal(const char* wal_path);
    void set_enabled(bool enabled) noexcept { enabled_ = enabled; }
    bool is_enabled() const noexcept { return enabled_; }

    // w_eff = ln(1 + count * exp(-lambda * dt))
    float get_decayed_boost(std::string_view py_key, std::string_view word) const;
    void record_commit(std::string_view py_key, std::string_view word);

    const std::vector<UserCustomEntry>* lookup_custom(std::string_view py_key) const;

    size_t import_tsv(std::string_view tsv_content);
    std::string export_tsv() const;
    void clear();

    uint32_t learned_count() const noexcept { return static_cast<uint32_t>(learned_.size()); }
    uint32_t custom_count() const noexcept { return total_custom_count_; }

private:
    struct LearnedStat {
        float count = 0.0f;
        uint64_t tick = 0;
    };

    void append_wal_line(std::string_view line);
    void rewrite_wal();

    bool enabled_ = true;
    int wal_fd_ = -1;
    std::string wal_path_;
    uint64_t clock_ = 0;
    uint32_t total_custom_count_ = 0;

    // Key: "pinyin|word"
    std::unordered_map<std::string, LearnedStat> learned_;
    // Key: clean_pinyin (or abbr) -> custom words
    std::unordered_map<std::string, std::vector<UserCustomEntry>> custom_by_key_;
};

} // namespace purekey

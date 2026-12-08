#pragma once

#include <cstddef>
#include <cstdint>
#include <string_view>
#include <vector>

namespace purekey {

constexpr uint32_t kPKDictVersion = 1;
constexpr size_t kPKDictHeaderSize = 192;
constexpr size_t kPKDictAlignment = 64;

enum EntryFlags : uint8_t {
    kEntrySingleChar = 0x01,
    kEntryPhrase     = 0x02,
    kEntryAbbr       = 0x04,
    kEntryEnglish    = 0x08,
    kEntryApostrophe = 0x10,
};

#pragma pack(push, 1)
struct PKDictHeader {
    char     magic[4];
    uint32_t version;
    uint32_t flags;
    uint32_t header_size;
    uint64_t file_size;
    uint32_t body_crc32;
    uint32_t header_crc32;

    uint64_t trie_base_off;
    uint64_t trie_check_off;
    uint64_t trie_out_off;
    uint32_t trie_num_states;
    uint32_t span_count;

    uint64_t spans_off;
    uint64_t postings_off;
    uint32_t postings_count;
    uint32_t word_count;

    uint64_t lexicon_off;
    uint64_t strpool_off;
    uint64_t strpool_size;

    uint64_t bigram_off;
    uint32_t bigram_count;
    uint32_t char_8105_count;

    uint32_t abbr_indexed_words;
    uint32_t en_word_count;
    float    uni_qmin;
    float    uni_qmax;
    float    bi_qmin;
    float    bi_qmax;

    uint8_t  reserved[40];
};

struct PKPostingSpan {
    uint32_t start_idx;
    uint16_t count;
    uint16_t key_flags;
};

struct PKPosting {
    uint32_t word_id;
    uint8_t  q_weight;
    uint8_t  entry_flags;
    uint16_t reserved;
};

struct PKWordEntry {
    uint32_t word_str_off;
    uint32_t py_str_off;
    uint8_t  word_byte_len;
    uint8_t  word_char_len;
    uint8_t  base_q_weight;
    uint8_t  word_flags;
};

struct PKBigramEntry {
    uint32_t prev_word_id;
    uint32_t next_word_id;
    uint8_t  q_prob;
    uint8_t  flags;
    uint16_t reserved;
};
#pragma pack(pop)

static_assert(sizeof(PKDictHeader) == 192, "PKDictHeader must be 192 bytes");
static_assert(sizeof(PKPostingSpan) == 8, "PKPostingSpan must be 8 bytes");
static_assert(sizeof(PKPosting) == 8, "PKPosting must be 8 bytes");
static_assert(sizeof(PKWordEntry) == 12, "PKWordEntry must be 12 bytes");
static_assert(sizeof(PKBigramEntry) == 12, "PKBigramEntry must be 12 bytes");

struct PostingView {
    const PKPosting* data = nullptr;
    uint16_t count = 0;
    uint16_t key_flags = 0;
};

struct NextWordHit {
    uint32_t next_word_id;
    float log_prob;
};

class MMapDict {
public:
    MMapDict() = default;
    ~MMapDict();

    MMapDict(const MMapDict&) = delete;
    MMapDict& operator=(const MMapDict&) = delete;

    bool open(const char* path, bool verify_crc = false);
    void close();

    bool is_open() const noexcept { return mapped_ != nullptr; }
    uint64_t mapped_bytes() const noexcept { return mapped_size_; }
    double cold_start_ms() const noexcept { return cold_start_ms_; }
    const PKDictHeader* header() const noexcept { return hdr_; }

    static inline int char_code(char ch) noexcept {
        if (ch == '\'') return 27;
        if (ch >= 'a' && ch <= 'z') return static_cast<int>(ch - 'a') + 1;
        if (ch >= 'A' && ch <= 'Z') return static_cast<int>(ch - 'A') + 1;
        return 0;
    }

    inline int step_state(int state, char ch) const noexcept {
        if (state < 0 || static_cast<uint32_t>(state) >= hdr_->trie_num_states) return -1;
        const int c = char_code(ch);
        if (c == 0) return -1;
        const int b = base_[state];
        if (b <= 0) return -1;
        const int nxt = b + c;
        if (static_cast<uint32_t>(nxt) >= hdr_->trie_num_states || check_[nxt] != state) return -1;
        return nxt;
    }

    int traverse(std::string_view key) const noexcept;
    PostingView postings_at_state(int state) const noexcept;
    PostingView exact_lookup(std::string_view key) const noexcept;

    void prefix_collect(std::string_view prefix, size_t max_spans, std::vector<int>& out_states) const;

    inline const PKWordEntry& word_entry(uint32_t word_id) const noexcept {
        return lexicon_[word_id];
    }

    inline std::string_view word_str(uint32_t word_id) const noexcept {
        const auto& e = lexicon_[word_id];
        return std::string_view(strpool_ + e.word_str_off, e.word_byte_len);
    }

    inline const char* word_cstr(uint32_t word_id) const noexcept {
        return strpool_ + lexicon_[word_id].word_str_off;
    }

    inline const char* pinyin_cstr(uint32_t word_id) const noexcept {
        return strpool_ + lexicon_[word_id].py_str_off;
    }

    inline float unigram_logp(uint8_t q) const noexcept {
        return uni_lut_[q];
    }

    inline float bigram_logp(uint8_t q) const noexcept {
        return bi_lut_[q];
    }

    // 二元表保留词号：kBigramBos 作前词表示分句开头；(前词, kBigramBackoff) 存该前词的回退权重
    static constexpr uint32_t kBigramBos = 0xFFFFFFFEu;
    static constexpr uint32_t kBigramBackoff = 0xFFFFFFFFu;

    bool lookup_bigram(uint32_t prev_word_id, uint32_t next_word_id, float& out_logp) const noexcept;

    // 前词没有收录这条搭配时，回退到一元概率要加的对数权重（没有记录则为 0）
    inline float backoff_logp(uint32_t prev_word_id) const noexcept {
        float lp = 0.0f;
        return lookup_bigram(prev_word_id, kBigramBackoff, lp) ? lp : 0.0f;
    }
    void top_next_words(uint32_t prev_word_id, size_t limit, std::vector<NextWordHit>& out) const;
    int32_t find_word_id(std::string_view surface_utf8) const;

private:
    int fd_ = -1;
    const uint8_t* mapped_ = nullptr;
    size_t mapped_size_ = 0;
    double cold_start_ms_ = 0.0;

    const PKDictHeader* hdr_ = nullptr;
    const int32_t* base_ = nullptr;
    const int32_t* check_ = nullptr;
    const int32_t* output_ = nullptr;
    const PKPostingSpan* spans_ = nullptr;
    const PKPosting* postings_ = nullptr;
    const PKWordEntry* lexicon_ = nullptr;
    const char* strpool_ = nullptr;
    const PKBigramEntry* bigrams_ = nullptr;

    float uni_lut_[256]{};
    float bi_lut_[256]{};
};

} // namespace purekey

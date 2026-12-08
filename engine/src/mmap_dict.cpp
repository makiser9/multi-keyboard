#include "mmap_dict.hpp"

#include <algorithm>
#include <chrono>
#include <cstring>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

namespace purekey {

namespace {

uint32_t crc32_ieee(const uint8_t* data, size_t len) noexcept {
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; ++i) {
        crc ^= data[i];
        for (int b = 0; b < 8; ++b) {
            const uint32_t mask = -(crc & 1u);
            crc = (crc >> 1) ^ (0xEDB88320u & mask);
        }
    }
    return ~crc;
}

} // namespace

MMapDict::~MMapDict() {
    close();
}

void MMapDict::close() {
    if (mapped_ != nullptr && mapped_size_ > 0) {
        munmap(const_cast<uint8_t*>(mapped_), mapped_size_);
    }
    if (fd_ >= 0) {
        ::close(fd_);
    }
    fd_ = -1;
    mapped_ = nullptr;
    mapped_size_ = 0;
    hdr_ = nullptr;
}

bool MMapDict::open(const char* path, bool verify_crc) {
    close();
    if (!path) return false;

    const auto t0 = std::chrono::steady_clock::now();

    fd_ = ::open(path, O_RDONLY);
    if (fd_ < 0) return false;

    struct stat st {};
    if (::fstat(fd_, &st) != 0 || st.st_size < static_cast<off_t>(kPKDictHeaderSize)) {
        close();
        return false;
    }

    const size_t fsize = static_cast<size_t>(st.st_size);
    if (fsize % kPKDictAlignment != 0) {
        close();
        return false;
    }

    void* addr = ::mmap(nullptr, fsize, PROT_READ, MAP_SHARED, fd_, 0);
    if (addr == MAP_FAILED) {
        close();
        return false;
    }
    ::madvise(addr, fsize, MADV_RANDOM);

    mapped_ = static_cast<const uint8_t*>(addr);
    mapped_size_ = fsize;
    hdr_ = reinterpret_cast<const PKDictHeader*>(mapped_);

    if (std::memcmp(hdr_->magic, "PKDC", 4) != 0 ||
        hdr_->version != kPKDictVersion ||
        hdr_->header_size != kPKDictHeaderSize ||
        hdr_->file_size != fsize) {
        close();
        return false;
    }

    if ((hdr_->trie_base_off % kPKDictAlignment) != 0 ||
        (hdr_->trie_check_off % kPKDictAlignment) != 0 ||
        (hdr_->trie_out_off % kPKDictAlignment) != 0 ||
        (hdr_->spans_off % kPKDictAlignment) != 0 ||
        (hdr_->postings_off % kPKDictAlignment) != 0 ||
        (hdr_->lexicon_off % kPKDictAlignment) != 0 ||
        (hdr_->strpool_off % kPKDictAlignment) != 0 ||
        (hdr_->bigram_off % kPKDictAlignment) != 0) {
        close();
        return false;
    }

    if (verify_crc) {
        uint8_t hdr_copy[kPKDictHeaderSize];
        std::memcpy(hdr_copy, mapped_, kPKDictHeaderSize);
        std::memset(hdr_copy + 28, 0, sizeof(uint32_t));
        if (crc32_ieee(hdr_copy, kPKDictHeaderSize) != hdr_->header_crc32) {
            close();
            return false;
        }
        if (crc32_ieee(mapped_ + kPKDictHeaderSize, fsize - kPKDictHeaderSize) != hdr_->body_crc32) {
            close();
            return false;
        }
    }

    base_ = reinterpret_cast<const int32_t*>(mapped_ + hdr_->trie_base_off);
    check_ = reinterpret_cast<const int32_t*>(mapped_ + hdr_->trie_check_off);
    output_ = reinterpret_cast<const int32_t*>(mapped_ + hdr_->trie_out_off);
    spans_ = reinterpret_cast<const PKPostingSpan*>(mapped_ + hdr_->spans_off);
    postings_ = reinterpret_cast<const PKPosting*>(mapped_ + hdr_->postings_off);
    lexicon_ = reinterpret_cast<const PKWordEntry*>(mapped_ + hdr_->lexicon_off);
    strpool_ = reinterpret_cast<const char*>(mapped_ + hdr_->strpool_off);
    bigrams_ = reinterpret_cast<const PKBigramEntry*>(mapped_ + hdr_->bigram_off);

    for (int q = 0; q < 256; ++q) {
        const float ratio = static_cast<float>(q) / 255.0f;
        uni_lut_[q] = hdr_->uni_qmin + ratio * (hdr_->uni_qmax - hdr_->uni_qmin);
        bi_lut_[q] = hdr_->bi_qmin + ratio * (hdr_->bi_qmax - hdr_->bi_qmin);
    }

    const auto t1 = std::chrono::steady_clock::now();
    cold_start_ms_ = std::chrono::duration<double, std::milli>(t1 - t0).count();
    return true;
}

int MMapDict::traverse(std::string_view key) const noexcept {
    if (!mapped_ || key.empty()) return -1;
    int s = 0;
    for (char ch : key) {
        s = step_state(s, ch);
        if (s < 0) return -1;
    }
    return s;
}

PostingView MMapDict::postings_at_state(int state) const noexcept {
    if (!mapped_ || state < 0 || static_cast<uint32_t>(state) >= hdr_->trie_num_states) {
        return {};
    }
    const int32_t span_id = output_[state];
    if (span_id < 0 || static_cast<uint32_t>(span_id) >= hdr_->span_count) {
        return {};
    }
    const auto& sp = spans_[span_id];
    return PostingView{postings_ + sp.start_idx, sp.count, sp.key_flags};
}

PostingView MMapDict::exact_lookup(std::string_view key) const noexcept {
    return postings_at_state(traverse(key));
}

void MMapDict::prefix_collect(std::string_view prefix, size_t max_spans, std::vector<int>& out_states) const {
    out_states.clear();
    const int start = traverse(prefix);
    if (start < 0) return;

    int queue_buf[96];
    size_t head = 0, tail = 0;
    queue_buf[tail++] = start;

    while (head < tail && out_states.size() < max_spans) {
        const int st = queue_buf[head++];
        if (st != start && output_[st] >= 0) {
            out_states.push_back(st);
            if (out_states.size() >= max_spans) break;
        }
        const int b = base_[st];
        if (b <= 0) continue;
        for (int c = 1; c <= 27 && tail < 96; ++c) {
            const int nxt = b + c;
            if (static_cast<uint32_t>(nxt) < hdr_->trie_num_states && check_[nxt] == st) {
                queue_buf[tail++] = nxt;
            }
        }
    }
}

bool MMapDict::lookup_bigram(uint32_t prev_word_id, uint32_t next_word_id, float& out_logp) const noexcept {
    if (!mapped_ || hdr_->bigram_count == 0) return false;
    int64_t lo = 0;
    int64_t hi = static_cast<int64_t>(hdr_->bigram_count) - 1;
    while (lo <= hi) {
        const int64_t mid = (lo + hi) >> 1;
        const auto& rec = bigrams_[mid];
        if (rec.prev_word_id == prev_word_id && rec.next_word_id == next_word_id) {
            out_logp = bi_lut_[rec.q_prob];
            return true;
        }
        if (rec.prev_word_id < prev_word_id ||
            (rec.prev_word_id == prev_word_id && rec.next_word_id < next_word_id)) {
            lo = mid + 1;
        } else {
            hi = mid - 1;
        }
    }
    return false;
}

void MMapDict::top_next_words(uint32_t prev_word_id, size_t limit, std::vector<NextWordHit>& out) const {
    out.clear();
    if (!mapped_ || hdr_->bigram_count == 0) return;

    // Lower-bound binary search for first record with rec.prev_word_id >= prev_word_id
    int64_t lo = 0;
    int64_t hi = static_cast<int64_t>(hdr_->bigram_count);
    while (lo < hi) {
        const int64_t mid = (lo + hi) >> 1;
        if (bigrams_[mid].prev_word_id < prev_word_id) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }

    std::vector<NextWordHit> all_hits;
    for (uint32_t idx = static_cast<uint32_t>(lo);
         idx < hdr_->bigram_count && bigrams_[idx].prev_word_id == prev_word_id;
         ++idx) {
        if (bigrams_[idx].next_word_id >= hdr_->word_count) continue; // 回退权重条目不是真实后词
        all_hits.push_back(NextWordHit{bigrams_[idx].next_word_id, bi_lut_[bigrams_[idx].q_prob]});
    }
    std::sort(all_hits.begin(), all_hits.end(), [](const NextWordHit& a, const NextWordHit& b) {
        return a.log_prob > b.log_prob;
    });
    if (all_hits.size() > limit) {
        all_hits.resize(limit);
    }
    out = std::move(all_hits);
}

int32_t MMapDict::find_word_id(std::string_view surface_utf8) const {
    if (!mapped_ || surface_utf8.empty()) return -1;
    const size_t blen = surface_utf8.size();
    if (blen > 255) return -1;
    for (uint32_t wid = 0; wid < hdr_->word_count; ++wid) {
        const auto& e = lexicon_[wid];
        if (e.word_byte_len == blen &&
            std::memcmp(strpool_ + e.word_str_off, surface_utf8.data(), blen) == 0) {
            return static_cast<int32_t>(wid);
        }
    }
    return -1;
}

} // namespace purekey

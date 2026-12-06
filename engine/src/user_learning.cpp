#include "user_learning.hpp"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sstream>
#include <unistd.h>

namespace purekey {

UserLearningStore::~UserLearningStore() {
    if (wal_fd_ >= 0) {
        ::close(wal_fd_);
        wal_fd_ = -1;
    }
}

bool UserLearningStore::open_wal(const char* wal_path) {
    if (wal_fd_ >= 0) {
        ::close(wal_fd_);
        wal_fd_ = -1;
    }
    wal_path_.clear();
    if (!wal_path || wal_path[0] == '\0') return false;

    wal_path_ = wal_path;
    int rfd = ::open(wal_path, O_RDONLY);
    if (rfd >= 0) {
        std::string content;
        char buf[4096];
        ssize_t n = 0;
        while ((n = ::read(rfd, buf, sizeof(buf))) > 0) {
            content.append(buf, static_cast<size_t>(n));
        }
        ::close(rfd);
        import_tsv(content);
    }

    wal_fd_ = ::open(wal_path, O_WRONLY | O_CREAT | O_APPEND, 0600);
    return wal_fd_ >= 0;
}

void UserLearningStore::append_wal_line(std::string_view line) {
    if (wal_fd_ < 0 || line.empty()) return;
    [[maybe_unused]] const ssize_t w = ::write(wal_fd_, line.data(), line.size());
}

void UserLearningStore::rewrite_wal() {
    if (wal_path_.empty()) return;
    if (wal_fd_ >= 0) {
        ::close(wal_fd_);
        wal_fd_ = -1;
    }
    const std::string snap = export_tsv();
    int fd = ::open(wal_path_.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd >= 0) {
        if (!snap.empty()) {
            [[maybe_unused]] const ssize_t w = ::write(fd, snap.data(), snap.size());
        }
        ::close(fd);
    }
    wal_fd_ = ::open(wal_path_.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0600);
}

float UserLearningStore::get_decayed_boost(std::string_view py_key, std::string_view word) const {
    std::string k;
    k.reserve(py_key.size() + 1 + word.size());
    k.append(py_key);
    k.push_back('|');
    k.append(word);

    const auto it = learned_.find(k);
    if (it == learned_.end()) return 0.0f;

    const uint64_t age = (clock_ > it->second.tick) ? (clock_ - it->second.tick) : 0;
    const float w_eff = std::log(1.0f + it->second.count * std::exp(-kDecayLambda * static_cast<float>(age)));
    return w_eff * 2.4f;
}

void UserLearningStore::record_commit(std::string_view py_key, std::string_view word) {
    if (!enabled_ || py_key.empty() || word.empty()) return;

    std::string clean_py;
    clean_py.reserve(py_key.size());
    for (char c : py_key) {
        if (c != '\'') clean_py.push_back(c);
    }
    if (clean_py.empty()) return;

    ++clock_;
    std::string k = clean_py + "|" + std::string(word);
    auto it = learned_.find(k);
    if (it != learned_.end()) {
        const uint64_t age = (clock_ > it->second.tick) ? (clock_ - it->second.tick) : 0;
        const float decayed = it->second.count * std::exp(-kDecayLambda * static_cast<float>(age));
        it->second = LearnedStat{decayed + 1.0f, clock_};
    } else {
        learned_.emplace(std::move(k), LearnedStat{1.0f, clock_});
    }

    char line[256];
    const int len = std::snprintf(line, sizeof(line), "%.*s\t%s\t100\tlearned\n",
                                  static_cast<int>(word.size()), word.data(), clean_py.c_str());
    if (len > 0) {
        append_wal_line(std::string_view(line, static_cast<size_t>(std::min<int>(len, sizeof(line) - 1))));
    }
}

const std::vector<UserCustomEntry>* UserLearningStore::lookup_custom(std::string_view py_key) const {
    auto it = custom_by_key_.find(std::string(py_key));
    return (it != custom_by_key_.end()) ? &it->second : nullptr;
}

size_t UserLearningStore::import_tsv(std::string_view tsv_content) {
    size_t imported = 0;
    size_t pos = 0;
    while (pos < tsv_content.size()) {
        size_t nl = tsv_content.find('\n', pos);
        if (nl == std::string_view::npos) nl = tsv_content.size();
        std::string_view line = tsv_content.substr(pos, nl - pos);
        pos = nl + 1;

        while (!line.empty() && (line.back() == '\r' || line.back() == ' ' || line.back() == '\t')) {
            line.remove_suffix(1);
        }
        while (!line.empty() && (line.front() == ' ' || line.front() == '\t')) {
            line.remove_prefix(1);
        }
        if (line.empty() || line.front() == '#') continue;

        // Parse columns separated by tab or whitespace: word \t pinyin [\t freq [\t source]]
        std::vector<std::string_view> cols;
        size_t cpos = 0;
        while (cpos < line.size()) {
            while (cpos < line.size() && (line[cpos] == '\t' || line[cpos] == ' ')) ++cpos;
            if (cpos >= line.size()) break;
            size_t end = cpos;
            while (end < line.size() && line[end] != '\t' && line[end] != ' ') ++end;
            cols.push_back(line.substr(cpos, end - cpos));
            cpos = end;
        }
        if (cols.size() < 2) continue;

        std::string word(cols[0]);
        std::string clean_py;
        for (char c : cols[1]) {
            if (c >= 'A' && c <= 'Z') clean_py.push_back(static_cast<char>(c - 'A' + 'a'));
            else if (c >= 'a' && c <= 'z') clean_py.push_back(c);
        }
        if (word.empty() || clean_py.empty()) continue;

        uint32_t freq = 1000;
        if (cols.size() >= 3) {
            const long v = std::strtol(std::string(cols[2]).c_str(), nullptr, 10);
            if (v > 0) freq = static_cast<uint32_t>(v);
        }
        const bool is_learned = (cols.size() >= 4 && cols[3] == "learned");

        if (is_learned) {
            ++clock_;
            learned_[clean_py + "|" + word] = LearnedStat{std::max(1.0f, static_cast<float>(freq) / 100.0f), clock_};
        } else {
            auto& bucket = custom_by_key_[clean_py];
            auto ex = std::find_if(bucket.begin(), bucket.end(), [&](const UserCustomEntry& e) {
                return e.word == word;
            });
            if (ex != bucket.end()) {
                ex->freq = std::max(ex->freq, freq);
            } else {
                bucket.push_back(UserCustomEntry{word, clean_py, freq});
                ++total_custom_count_;
            }
            std::sort(bucket.begin(), bucket.end(), [](const UserCustomEntry& a, const UserCustomEntry& b) {
                return a.freq > b.freq;
            });
        }
        ++imported;
    }

    if (imported > 0 && !wal_path_.empty() && wal_fd_ >= 0) {
        rewrite_wal();
    }
    return imported;
}

std::string UserLearningStore::export_tsv() const {
    std::ostringstream oss;
    oss << "# PureKey Local User Lexicon Snapshot v1.0\n";
    oss << "# word\tpinyin\tfreq\tsource\n";

    for (const auto& [py, vec] : custom_by_key_) {
        for (const auto& item : vec) {
            oss << item.word << '\t' << py << '\t' << item.freq << "\tcustom\n";
        }
    }
    for (const auto& [key, stat] : learned_) {
        const size_t bar = key.find('|');
        if (bar == std::string::npos) continue;
        const std::string py = key.substr(0, bar);
        const std::string word = key.substr(bar + 1);
        const uint64_t age = (clock_ > stat.tick) ? (clock_ - stat.tick) : 0;
        const int eff = std::max(1, static_cast<int>(std::lround(stat.count * std::exp(-kDecayLambda * static_cast<float>(age)) * 100.0f)));
        oss << word << '\t' << py << '\t' << eff << "\tlearned\n";
    }
    return oss.str();
}

void UserLearningStore::clear() {
    learned_.clear();
    custom_by_key_.clear();
    clock_ = 0;
    total_custom_count_ = 0;
    rewrite_wal();
}

} // namespace purekey

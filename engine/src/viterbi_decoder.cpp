#include "viterbi_decoder.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <unordered_map>
#include <unordered_set>

namespace purekey {

namespace {

size_t utf8_codepoint_count(std::string_view s) noexcept {
    size_t count = 0;
    for (unsigned char c : s) {
        if ((c & 0xC0u) != 0x80u) ++count;
    }
    return count;
}

void split_utf8_chars(std::string_view s, std::vector<std::string_view>& out) {
    out.clear();
    size_t i = 0;
    while (i < s.size()) {
        const unsigned char c = static_cast<unsigned char>(s[i]);
        size_t len = 1;
        if ((c & 0x80u) == 0) len = 1;
        else if ((c & 0xE0u) == 0xC0u) len = 2;
        else if ((c & 0xF0u) == 0xE0u) len = 3;
        else if ((c & 0xF8u) == 0xF0u) len = 4;
        if (i + len > s.size()) break;
        out.push_back(s.substr(i, len));
        i += len;
    }
}

bool is_cjk_ideograph(std::string_view ch) noexcept {
    if (ch.size() < 3) return false;
    const unsigned char b0 = static_cast<unsigned char>(ch[0]);
    const unsigned char b1 = static_cast<unsigned char>(ch[1]);
    const unsigned char b2 = static_cast<unsigned char>(ch[2]);
    if (ch.size() == 3) {
        const uint32_t cp = ((b0 & 0x0Fu) << 12) | ((b1 & 0x3Fu) << 6) | (b2 & 0x3Fu);
        return (cp >= 0x3400u && cp <= 0x9FFFu);
    }
    if (ch.size() == 4) {
        const unsigned char b3 = static_cast<unsigned char>(ch[3]);
        const uint32_t cp = ((b0 & 0x07u) << 18) | ((b1 & 0x3Fu) << 12) | ((b2 & 0x3Fu) << 6) | (b3 & 0x3Fu);
        return (cp >= 0x20000u && cp <= 0x323AFu);
    }
    return false;
}

bool is_literature_stop_char(std::string_view ch) noexcept {
    static constexpr std::string_view kStops[] = {
        "的","了","在","是","和","与","及","对","将","为","等","有","而","或","由","从",
        "被","把","于","但","并","其","该","此","也","都","就","可","能","以","个","中",
        "这","那","之","更","很","最","不","无","未","已","曾","则","即","若","如","所"
    };
    for (const auto& st : kStops) {
        if (ch == st) return true;
    }
    return false;
}

void copy_to_cstr(std::string_view src, char* dst, size_t cap) noexcept {
    if (cap == 0) return;
    const size_t n = std::min(src.size(), cap - 1);
    if (n > 0) std::memcpy(dst, src.data(), n);
    dst[n] = '\0';
}

} // namespace

bool ViterbiDecoder::open_mmap(const char* pkdict_path, bool verify_crc) {
    reset();
    return dict_.open(pkdict_path, verify_crc);
}

bool ViterbiDecoder::open_user_store(const char* wal_path) {
    return user_store_.open_wal(wal_path);
}

void ViterbiDecoder::set_shuangpin(bool enabled) {
    if (enabled && t9_enabled_) {
        t9_enabled_ = false;
        reset();
    }
    if (shuangpin_enabled_ != enabled) {
        shuangpin_enabled_ = enabled;
        if (!raw_keys_.empty()) redecode();
    }
}

void ViterbiDecoder::set_t9(bool enabled) {
    if (enabled && shuangpin_enabled_) {
        shuangpin_enabled_ = false;
    }
    if (t9_enabled_ != enabled) {
        t9_enabled_ = enabled;
        reset();
    }
}

void ViterbiDecoder::set_fuzzy(bool enabled) {
    if (fuzzy_enabled_ != enabled) {
        fuzzy_enabled_ = enabled;
        if (!raw_keys_.empty()) redecode();
    }
}

void ViterbiDecoder::set_learning_enabled(bool enabled) {
    user_store_.set_enabled(enabled);
}

void ViterbiDecoder::set_context(std::string_view prev_word_utf8) {
    last_committed_word_.clear();
    last_committed_wid_ = -1;

    if (!prev_word_utf8.empty()) {
        // Direct match first
        if (dict_.is_open()) {
            const int32_t direct_wid = dict_.find_word_id(prev_word_utf8);
            if (direct_wid >= 0) {
                last_committed_wid_ = direct_wid;
                last_committed_word_ = std::string(prev_word_utf8);
            }
        }
        // Longest suffix match (up to 6 UTF-8 chars) when given trailing context before cursor
        if (last_committed_wid_ < 0) {
            std::vector<std::string_view> cps;
            split_utf8_chars(prev_word_utf8, cps);
            const size_t max_len = std::min<size_t>(6, cps.size());
            for (size_t len = max_len; len >= 1; --len) {
                const char* start_ptr = cps[cps.size() - len].data();
                const char* end_ptr = cps.back().data() + cps.back().size();
                std::string_view suf(start_ptr, static_cast<size_t>(end_ptr - start_ptr));
                if (last_committed_word_.empty()) {
                    last_committed_word_ = std::string(suf);
                }
                if (dict_.is_open()) {
                    const int32_t wid = dict_.find_word_id(suf);
                    if (wid >= 0) {
                        last_committed_wid_ = wid;
                        last_committed_word_ = std::string(suf);
                        break;
                    }
                }
                if (len == 1) break;
            }
        }
    }

    if (!raw_keys_.empty()) {
        redecode();
    } else {
        populate_next_word_predictions();
    }
}

void ViterbiDecoder::push_key(char key, float norm_x, float norm_y, float key_w, float key_h) {
    if (key >= 'A' && key <= 'Z') {
        key = static_cast<char>(key - 'A' + 'a');
    }
    if (t9_enabled_) {
        if (key == '1') {
            if (raw_keys_.empty() || raw_keys_.back() == '\'') return;
            key = '\'';
        }
        if (!((key >= '2' && key <= '9') || (key >= 'a' && key <= 'z') || key == '\'')) {
            return;
        }
        locked_t9_syllable_.clear();
        selected_t9_index_ = 0;
        raw_keys_.push_back(key);
        touches_.push_back(TouchKeySample{key, {}, 0});
        redecode();
        return;
    }
    if (!((key >= 'a' && key <= 'z') || key == '\'')) {
        return;
    }
    raw_keys_.push_back(key);
    touches_.push_back(algebra_.evaluate_touch(key, norm_x, norm_y, key_w, key_h));
    redecode();
}

bool ViterbiDecoder::backspace() {
    if (raw_keys_.empty()) return false;
    raw_keys_.pop_back();
    if (!touches_.empty()) touches_.pop_back();
    locked_t9_syllable_.clear();
    selected_t9_index_ = 0;
    if (raw_keys_.empty()) {
        segmented_preview_.clear();
        t9_syllables_.clear();
        populate_next_word_predictions();
    } else {
        redecode();
    }
    return true;
}

void ViterbiDecoder::reset() {
    raw_keys_.clear();
    touches_.clear();
    segmented_preview_.clear();
    candidates_.clear();
    t9_syllables_.clear();
    locked_t9_syllable_.clear();
    selected_t9_index_ = 0;
}

const char* ViterbiDecoder::get_t9_syllable(size_t index) const noexcept {
    if (index >= t9_syllables_.size()) return "";
    return t9_syllables_[index].c_str();
}

bool ViterbiDecoder::select_t9_syllable(size_t index) {
    if (!t9_enabled_ || raw_keys_.empty()) return false;
    if (index >= t9_syllables_.size()) {
        locked_t9_syllable_.clear();
        selected_t9_index_ = 0;
        redecode();
        return true;
    }
    locked_t9_syllable_ = t9_syllables_[index];
    selected_t9_index_ = static_cast<int32_t>(index);
    redecode();
    return true;
}

bool ViterbiDecoder::get_candidate(size_t index, PKCandidateOut& out) const noexcept {
    if (index >= candidates_.size()) return false;
    out = candidates_[index];
    return true;
}

size_t ViterbiDecoder::select_candidate(size_t index, char* committed_buf, size_t buf_cap) {
    if (index >= candidates_.size()) {
        if (committed_buf && buf_cap > 0) committed_buf[0] = '\0';
        return 0;
    }

    const PKCandidateOut chosen = candidates_[index];
    const std::string_view word_sv(chosen.word);
    if (committed_buf && buf_cap > 0) {
        copy_to_cstr(word_sv, committed_buf, buf_cap);
    }

    if (!chosen.is_prediction && chosen.raw_key[0] != '\0' && word_sv != chosen.raw_key) {
        user_store_.record_commit(chosen.raw_key, word_sv);
        if (!last_committed_word_.empty()) {
            user_store_.record_bigram(last_committed_word_, word_sv);
        }
    }

    last_committed_word_ = chosen.word;
    last_committed_wid_ = dict_.is_open() ? dict_.find_word_id(word_sv) : -1;

    if (chosen.is_prediction) {
        populate_next_word_predictions();
        return word_sv.size();
    }

    size_t cut = std::min<size_t>(raw_keys_.size(), std::max<size_t>(1, chosen.consumed_keys));
    while (cut < raw_keys_.size() && raw_keys_[cut] == '\'') {
        ++cut;
    }

    raw_keys_.erase(0, cut);
    if (cut <= touches_.size()) {
        touches_.erase(touches_.begin(), touches_.begin() + static_cast<std::ptrdiff_t>(cut));
    } else {
        touches_.clear();
    }
    locked_t9_syllable_.clear();
    selected_t9_index_ = 0;

    if (!raw_keys_.empty()) {
        redecode();
    } else {
        segmented_preview_.clear();
        t9_syllables_.clear();
        populate_next_word_predictions();
    }

    return word_sv.size();
}

size_t ViterbiDecoder::import_tsv(std::string_view tsv_utf8) {
    const size_t n = user_store_.import_tsv(tsv_utf8);
    if (n > 0 && !raw_keys_.empty()) redecode();
    return n;
}

bool ViterbiDecoder::synthesize_pinyin(
    std::string_view cjk_word,
    std::string& out_clean_py,
    std::string& out_abbr_py
) const {
    out_clean_py.clear();
    out_abbr_py.clear();
    if (!dict_.is_open() || cjk_word.empty()) return false;

    std::vector<std::string_view> cps;
    split_utf8_chars(cjk_word, cps);
    if (cps.empty()) return false;

    size_t idx = 0;
    while (idx < cps.size()) {
        const size_t max_l = std::min<size_t>(6, cps.size() - idx);
        int32_t matched_wid = -1;
        size_t matched_len = 0;
        for (size_t l = max_l; l >= 1; --l) {
            const char* s_ptr = cps[idx].data();
            const char* e_ptr = cps[idx + l - 1].data() + cps[idx + l - 1].size();
            std::string_view sub(s_ptr, static_cast<size_t>(e_ptr - s_ptr));
            const int32_t wid = dict_.find_word_id(sub);
            if (wid >= 0) {
                matched_wid = wid;
                matched_len = l;
                break;
            }
            if (l == 1) break;
        }
        if (matched_wid < 0) return false;

        std::string_view py_sv(dict_.pinyin_cstr(static_cast<uint32_t>(matched_wid)));
        if (py_sv.empty()) return false;
        bool at_start = true;
        for (char c : py_sv) {
            if (c == '\'') {
                at_start = true;
                continue;
            }
            if (c >= 'a' && c <= 'z') {
                out_clean_py.push_back(c);
                if (at_start) {
                    out_abbr_py.push_back(c);
                    at_start = false;
                }
            }
        }
        idx += matched_len;
    }
    return !out_clean_py.empty();
}

size_t ViterbiDecoder::learn_text(std::string_view utf8_text) {
    if (!dict_.is_open() || utf8_text.empty()) return 0;

    std::vector<std::string_view> all_cps;
    split_utf8_chars(utf8_text, all_cps);
    if (all_cps.empty()) return 0;

    // 1. Extract clean technical content chunks (contiguous CJK runs split by punctuation & stop chars)
    std::vector<std::vector<std::string_view>> chunks;
    std::vector<std::string_view> cur_chunk;
    for (const auto& cp : all_cps) {
        if (is_cjk_ideograph(cp) && !is_literature_stop_char(cp)) {
            cur_chunk.push_back(cp);
        } else {
            if (cur_chunk.size() >= 2) {
                chunks.push_back(std::move(cur_chunk));
            }
            cur_chunk.clear();
        }
    }
    if (cur_chunk.size() >= 2) {
        chunks.push_back(std::move(cur_chunk));
    }
    if (chunks.empty()) return 0;

    // 2. Count candidate n-grams (length 2..8) across chunks to discover repeated domain terminology
    std::unordered_map<std::string, uint32_t> ngram_counts;
    for (const auto& chk : chunks) {
        if (chk.size() >= 2 && chk.size() <= 8) {
            const char* s_ptr = chk.front().data();
            const char* e_ptr = chk.back().data() + chk.back().size();
            std::string full_chk(s_ptr, static_cast<size_t>(e_ptr - s_ptr));
            // Self-contained technical phrase between delimiters gets immediate salience
            ngram_counts[full_chk] += 2;
        }
        for (size_t i = 0; i < chk.size(); ++i) {
            const size_t max_l = std::min<size_t>(8, chk.size() - i);
            for (size_t l = 2; l <= max_l; ++l) {
                const char* s_ptr = chk[i].data();
                const char* e_ptr = chk[i + l - 1].data() + chk[i + l - 1].size();
                ngram_counts[std::string(s_ptr, static_cast<size_t>(e_ptr - s_ptr))] += 1;
            }
        }
    }

    size_t learned_terms = 0;
    std::unordered_set<std::string> novel_registered;

    // Register high-confidence novel multi-char terms (occurring >= 2 times or self-contained technical chunks)
    for (const auto& [term, cnt] : ngram_counts) {
        if (cnt < 2) continue;
        if (dict_.find_word_id(term) >= 0) continue; // Already in base lexicon; will boost during segmentation pass
        std::string clean_py, abbr_py;
        if (synthesize_pinyin(term, clean_py, abbr_py)) {
            const uint32_t freq = std::min<uint32_t>(12000, 2200 + cnt * 450);
            user_store_.upsert_custom_term(term, clean_py, abbr_py, freq, true);
            novel_registered.insert(term);
            ++learned_terms;
        }
    }

    // 3. Segment each chunk to boost existing domain terms and learn domain 2-gram collocations
    for (const auto& chk : chunks) {
        size_t idx = 0;
        std::string prev_seg;
        while (idx < chk.size()) {
            const size_t max_l = std::min<size_t>(8, chk.size() - idx);
            std::string matched_term;
            std::string matched_py;
            size_t matched_len = 1;

            for (size_t l = max_l; l >= 2; --l) {
                const char* s_ptr = chk[idx].data();
                const char* e_ptr = chk[idx + l - 1].data() + chk[idx + l - 1].size();
                std::string_view sub(s_ptr, static_cast<size_t>(e_ptr - s_ptr));
                const int32_t wid = dict_.find_word_id(sub);
                if (wid >= 0) {
                    matched_term.assign(sub);
                    matched_py.assign(dict_.pinyin_cstr(static_cast<uint32_t>(wid)));
                    matched_len = l;
                    break;
                }
                if (novel_registered.find(std::string(sub)) != novel_registered.end()) {
                    matched_term.assign(sub);
                    matched_len = l;
                    break;
                }
            }

            if (!matched_term.empty()) {
                if (!matched_py.empty()) {
                    user_store_.record_commit(matched_py, matched_term);
                    ++learned_terms;
                }
                if (!prev_seg.empty() && prev_seg != matched_term) {
                    user_store_.record_bigram(prev_seg, matched_term);
                }
                prev_seg = matched_term;
            } else {
                prev_seg.assign(chk[idx]);
            }
            idx += matched_len;
        }
    }

    if (learned_terms > 0 && !raw_keys_.empty()) {
        redecode();
    }
    return learned_terms;
}

std::string ViterbiDecoder::export_tsv() const {
    return user_store_.export_tsv();
}

void ViterbiDecoder::clear_user_dict() {
    user_store_.clear();
    if (!raw_keys_.empty()) redecode();
}

void ViterbiDecoder::fill_stats(PKEngineStats& out_stats) const noexcept {
    std::memset(&out_stats, 0, sizeof(out_stats));
    if (dict_.is_open() && dict_.header()) {
        out_stats.mapped_dict_bytes = dict_.mapped_bytes();
        out_stats.trie_states = dict_.header()->trie_num_states;
        out_stats.word_count = dict_.header()->word_count;
        out_stats.bigram_count = dict_.header()->bigram_count;
        out_stats.cold_start_ms = dict_.cold_start_ms();
    }
    out_stats.user_learned_count = user_store_.learned_count();
    out_stats.user_custom_count = user_store_.custom_count();
}

void ViterbiDecoder::populate_next_word_predictions() {
    candidates_.clear();
    if (!dict_.is_open() || last_committed_wid_ < 0) return;

    std::vector<NextWordHit> hits;
    dict_.top_next_words(static_cast<uint32_t>(last_committed_wid_), 8, hits);
    for (const auto& h : hits) {
        PKCandidateOut c{};
        copy_to_cstr(dict_.word_str(h.next_word_id), c.word, sizeof(c.word));
        c.consumed_keys = 0;
        c.is_prediction = 1;
        c.is_english = 0;
        c.score = h.log_prob;
        candidates_.push_back(c);
    }
}

void ViterbiDecoder::redecode() {
    candidates_.clear();
    segmented_preview_ = raw_keys_;
    if (raw_keys_.empty() || !dict_.is_open()) return;

    const size_t n = raw_keys_.size();
    std::vector<std::vector<DagEdge>> dag(n);

    std::string clean_full;
    clean_full.reserve(n);
    for (char ch : raw_keys_) {
        if (ch != '\'') clean_full.push_back(ch);
    }

    auto add_posting_edges = [&](size_t i, size_t j, std::string_view lookup_key,
                                 const PostingView& pv, float extra_penalty,
                                 bool allow_abbr, bool explicit_apostrophe_span,
                                 std::string_view override_syll) {
        if (!pv.data || pv.count == 0) return;
        const size_t span_chars = j - i;
        size_t added = 0;
        for (uint16_t k = 0; k < pv.count && added < 6; ++k) {
            const auto& post = pv.data[k];
            if ((post.entry_flags & kEntryAbbr) && !allow_abbr) continue;
            if ((post.entry_flags & kEntryEnglish) && !(i == 0 && j == n)) continue;

            const auto& went = dict_.word_entry(post.word_id);
            const std::string_view w_sv = dict_.word_str(post.word_id);
            const float base_lp = dict_.unigram_logp(post.q_weight);
            const bool is_multi = (went.word_char_len >= 2);

            float apo_pen = 0.0f;
            if ((post.entry_flags & kEntryApostrophe) && !explicit_apostrophe_span) {
                // Without explicit apostrophe (e.g. `xian`), keep `先` slightly ahead of `西安` unless 2-gram context boosts `西安`
                apo_pen = -0.55f;
            }

            const float span_bonus = static_cast<float>(span_chars) * (shuangpin_enabled_ ? 2.15f : 1.55f)
                                   + (is_multi ? 2.65f : 0.0f);
            const float u_boost = user_store_.get_decayed_boost(lookup_key, w_sv);

            DagEdge edge;
            edge.to = static_cast<uint16_t>(j);
            edge.word_id = static_cast<int32_t>(post.word_id);
            edge.word.assign(w_sv);
            edge.syll = override_syll.empty() ? std::string(dict_.pinyin_cstr(post.word_id)) : std::string(override_syll);
            edge.raw_key.assign(lookup_key);
            edge.score = base_lp + span_bonus + extra_penalty + apo_pen + u_boost - static_cast<float>(added) * 0.12f;
            edge.is_sep = false;
            edge.is_english = (post.entry_flags & kEntryEnglish) != 0;
            dag[i].push_back(std::move(edge));
            ++added;
        }
    };

    // 1. Build Syllable Lattice DAG (Shuangpin or Quanpin + Fuzzy + 2D Gaussian Spatial Typos + User Custom Dict)
    std::vector<FuzzyVariant> fuzzy_buf;
    for (size_t i = 0; i < n; ++i) {
        if (raw_keys_[i] == '\'') {
            DagEdge sep;
            sep.to = static_cast<uint16_t>(i + 1);
            sep.is_sep = true;
            dag[i].push_back(std::move(sep));
            continue;
        }

        if (shuangpin_enabled_) {
            const size_t max_j = std::min<size_t>(n, i + 18);
            for (size_t j = i + 2; j <= max_j; j += 2) {
                std::string_view sp_span(raw_keys_.data() + i, j - i);
                if (sp_span.find('\'') != std::string_view::npos) break;
                std::string full_py, seg_py;
                if (algebra_.expand_xiaohe_span(sp_span, full_py, seg_py)) {
                    const PostingView pv = dict_.exact_lookup(full_py);
                    add_posting_edges(i, j, full_py, pv, 0.0f, false, true, seg_py);

                    if (const auto* cust = user_store_.lookup_custom(full_py)) {
                        for (size_t cidx = 0; cidx < cust->size() && cidx < 3; ++cidx) {
                            DagEdge ce;
                            ce.to = static_cast<uint16_t>(j);
                            ce.word = (*cust)[cidx].word;
                            ce.syll = seg_py;
                            ce.raw_key = full_py;
                            ce.score = -1.2f + static_cast<float>(j - i) * 2.2f + 3.2f;
                            dag[i].push_back(std::move(ce));
                        }
                    }
                }
            }
            if (i == n - 1) {
                std::string_view init_pref = algebra_.xiaohe_initial_prefix(raw_keys_[i]);
                if (!init_pref.empty()) {
                    PostingView pv = dict_.exact_lookup(init_pref);
                    if (pv.count > 0) {
                        add_posting_edges(i, i + 1, init_pref, pv, -2.0f, false, false, init_pref);
                    } else {
                        std::vector<int> pstates;
                        dict_.prefix_collect(init_pref, 3, pstates);
                        for (int st : pstates) {
                            add_posting_edges(i, i + 1, init_pref, dict_.postings_at_state(st), -2.4f, false, false, init_pref);
                        }
                    }
                }
            }
            continue;
        }

        if (t9_enabled_) {
            if (i == 0) {
                algebra_.collect_t9_prefix_syllables(raw_keys_, t9_syllables_);
            }
            struct T9Node {
                int state = 0;
                std::string py;
            };
            std::vector<T9Node> frontier;
            frontier.push_back(T9Node{0, ""});
            const size_t max_j = std::min<size_t>(n, i + 24);

            for (size_t j = i + 1; j <= max_j; ++j) {
                const char d = raw_keys_[j - 1];
                std::string_view letters;
                char single_buf[2] = {d, '\0'};
                if (d == '\'') {
                    letters = "'";
                } else if (d >= '2' && d <= '9') {
                    letters = SpellingAlgebra::t9_letters(d);
                } else {
                    letters = std::string_view(single_buf, 1);
                }

                std::vector<T9Node> next_f;
                next_f.reserve(frontier.size() * 3);
                for (const auto& cur_n : frontier) {
                    const size_t pos = cur_n.py.size();
                    for (char ch : letters) {
                        if (i == 0 && !locked_t9_syllable_.empty()) {
                            if (pos < locked_t9_syllable_.size() && ch != locked_t9_syllable_[pos]) {
                                continue;
                            }
                        }
                        const int nxt = dict_.step_state(cur_n.state, ch);
                        if (nxt >= 0 && next_f.size() < 160) {
                            T9Node nn{nxt, cur_n.py};
                            nn.py.push_back(ch);
                            next_f.push_back(std::move(nn));
                        }
                    }
                }

                if (d != '\'') {
                    bool any_exact_at_j = false;
                    for (const auto& nn : next_f) {
                        const PostingView pv = dict_.postings_at_state(nn.state);
                        if (pv.count == 0) continue;
                        const bool has_apo = (nn.py.find('\'') != std::string::npos);

                        if (i == 0 && !locked_t9_syllable_.empty()) {
                            // Verify each posting's canonical first syllable matches `locked_t9_syllable_`
                            for (uint16_t k = 0; k < pv.count; ++k) {
                                const auto& post = pv.data[k];
                                if (post.entry_flags & kEntryAbbr) continue;
                                std::string_view can_py(dict_.pinyin_cstr(post.word_id));
                                const size_t ap = can_py.find('\'');
                                std::string_view first_s = (ap == std::string_view::npos) ? can_py : can_py.substr(0, ap);
                                const bool match = (locked_t9_syllable_.size() == 1)
                                    ? (!first_s.empty() && first_s[0] == locked_t9_syllable_[0])
                                    : (first_s == locked_t9_syllable_);
                                if (match) {
                                    PostingView one_pv{&post, 1, pv.key_flags};
                                    add_posting_edges(i, j, nn.py, one_pv, 0.0f, false, has_apo, {});
                                    any_exact_at_j = true;
                                }
                            }
                        } else {
                            add_posting_edges(i, j, nn.py, pv, 0.0f, false, has_apo, {});
                            any_exact_at_j = true;
                        }
                    }

                    // Trailing 1-2 incomplete T9 digits at end of composition (`5` -> j/k/l -> `了`, `9349` -> wei + x...)
                    if (j == n && (j - i) <= 2 && !any_exact_at_j) {
                        const float stub_pen = (i == 0) ? -2.5f : -6.8f;
                        for (const auto& nn : next_f) {
                            std::vector<int> pstates;
                            dict_.prefix_collect(nn.py, 10, pstates);
                            decltype(PostingView{}.data) best_post = nullptr;
                            uint8_t best_kflags = 0;
                            for (int pst : pstates) {
                                const PostingView ppv = dict_.postings_at_state(pst);
                                for (uint16_t pk = 0; pk < ppv.count; ++pk) {
                                    const auto& post = ppv.data[pk];
                                    if (!(post.entry_flags & (kEntryPhrase | kEntryAbbr | kEntryEnglish))) {
                                        if (!best_post || post.q_weight > best_post->q_weight) {
                                            best_post = &post;
                                            best_kflags = ppv.key_flags;
                                        }
                                        break;
                                    }
                                }
                            }
                            if (best_post) {
                                PostingView single_pv{best_post, 1, best_kflags};
                                add_posting_edges(i, j, nn.py, single_pv, stub_pen, false, false, nn.py);
                            }
                        }
                    }
                }

                frontier = std::move(next_f);
                if (frontier.empty()) break;
            }
            continue;
        }

        // Quanpin incremental Trie walk from position `i` (up to 32 letters for 5-8 char academic terms)
        const size_t max_j = std::min<size_t>(n, i + 32);
        int cur_state = 0;
        bool trie_alive = true;

        for (size_t j = i + 1; j <= max_j; ++j) {
            const char ch = raw_keys_[j - 1];
            if (trie_alive) {
                cur_state = dict_.step_state(cur_state, ch);
                if (cur_state < 0) trie_alive = false;
            }
            if (ch == '\'') continue; // Span cannot end on trailing apostrophe

            std::string_view raw_span(raw_keys_.data() + i, j - i);
            const bool has_apo = (raw_span.find('\'') != std::string_view::npos);
            const bool is_full_input = (i == 0 && j == n);

            bool has_non_abbr_phrase = false;
            if (trie_alive) {
                const PostingView pv = dict_.postings_at_state(cur_state);
                if (pv.count > 0) {
                    add_posting_edges(i, j, raw_span, pv, 0.0f, false, has_apo, {});
                    for (uint16_t k = 0; k < pv.count; ++k) {
                        if ((pv.data[k].entry_flags & kEntryPhrase) && !(pv.data[k].entry_flags & kEntryAbbr)) {
                            has_non_abbr_phrase = true;
                            break;
                        }
                    }
                }
            }

            // Custom TSV & literature-learned entries check
            if (!has_apo) {
                if (const auto* cust = user_store_.lookup_custom(raw_span)) {
                    for (size_t cidx = 0; cidx < cust->size() && cidx < 4; ++cidx) {
                        DagEdge ce;
                        ce.to = static_cast<uint16_t>(j);
                        ce.word = (*cust)[cidx].word;
                        ce.syll = std::string(raw_span);
                        ce.raw_key = std::string(raw_span);
                        ce.score = -1.1f + static_cast<float>(j - i) * 1.65f + 3.6f - static_cast<float>(cidx) * 0.2f;
                        dag[i].push_back(std::move(ce));
                        has_non_abbr_phrase = true;
                    }
                }
                if (is_full_input && raw_span.size() >= 2) {
                    if (const auto* cabbr = user_store_.lookup_custom_abbr(raw_span)) {
                        for (size_t cidx = 0; cidx < cabbr->size() && cidx < 4; ++cidx) {
                            DagEdge ce;
                            ce.to = static_cast<uint16_t>(j);
                            ce.word = (*cabbr)[cidx].word;
                            ce.syll = std::string(raw_span);
                            ce.raw_key = (*cabbr)[cidx].pinyin;
                            ce.score = -1.8f + static_cast<float>(j - i) * 1.55f + 2.8f - static_cast<float>(cidx) * 0.2f;
                            dag[i].push_back(std::move(ce));
                        }
                    }
                }
            }

            // Fuzzy Pinyin Spelling Algebra edges
            if (fuzzy_enabled_ && !has_apo && raw_span.size() >= 2 && raw_span.size() <= 10) {
                algebra_.generate_fuzzy_variants(raw_span, fuzzy_buf);
                for (const auto& fv : fuzzy_buf) {
                    const PostingView fpv = dict_.exact_lookup(fv.key);
                    if (fpv.count > 0) {
                        add_posting_edges(i, j, fv.key, fpv, fv.penalty, false, false, {});
                    }
                }
            }

            // Goodman (2002) 2D Gaussian touch spatial neighbor typo edges (1-keystroke tolerance on spans 4..8)
            if (!has_non_abbr_phrase && !has_apo && raw_span.size() >= 4 && raw_span.size() <= 8) {
                std::string cand_key(raw_span);
                for (size_t pos = 0; pos < raw_span.size() && (i + pos) < touches_.size(); ++pos) {
                    const char orig = cand_key[pos];
                    const auto& tsample = touches_[i + pos];
                    for (size_t a = 0; a < tsample.alt_count; ++a) {
                        const char alt_ch = tsample.alts[a].key;
                        if (alt_ch == orig || alt_ch == '\'') continue;
                        cand_key[pos] = alt_ch;
                        const PostingView spv = dict_.exact_lookup(cand_key);
                        if (spv.count > 0) {
                            // Only accept multi-character lexical phrases for spatial error correction
                            for (uint16_t k = 0; k < spv.count; ++k) {
                                const auto& post = spv.data[k];
                                if ((post.entry_flags & kEntryPhrase) && !(post.entry_flags & kEntryAbbr)) {
                                    PostingView single_pv{&post, 1, spv.key_flags};
                                    add_posting_edges(i, j, cand_key, single_pv, tsample.alts[a].logp_penalty, false, false, {});
                                    break;
                                }
                            }
                        }
                    }
                    cand_key[pos] = orig;
                }
            }

            // Top-25k abbreviation edges on full-input span (`srf` -> `输入法`, `jjsjwl` -> `卷积神经网络`)
            if (is_full_input && !has_apo && raw_span.size() >= 2 && trie_alive) {
                const PostingView pv = dict_.postings_at_state(cur_state);
                if (pv.key_flags & kEntryAbbr) {
                    for (uint16_t k = 0; k < pv.count; ++k) {
                        if (pv.data[k].entry_flags & kEntryAbbr) {
                            PostingView abbr_pv{&pv.data[k], 1, kEntryAbbr};
                            add_posting_edges(i, j, raw_span, abbr_pv, -1.8f, true, false, raw_span);
                        }
                    }
                }
            }
        }

        // Trailing incomplete-syllable prefix completion inside multi-syllable sentences
        // (e.g. `jintianwansh` -> `今天晚上`, `rengongzhin` -> `人工智能` without dropping whole-sentence beam!)
        if (i > 0 && (n - i) >= 1 && (n - i) <= 5 && raw_keys_[n - 1] != '\'') {
            std::string_view trail_span(raw_keys_.data() + i, n - i);
            if (trail_span.find('\'') == std::string_view::npos) {
                bool has_edge_to_end = false;
                for (const auto& e : dag[i]) {
                    if (!e.is_sep && e.to == n) {
                        has_edge_to_end = true;
                        break;
                    }
                }
                if (!has_edge_to_end) {
                    std::vector<int> tstates;
                    dict_.prefix_collect(trail_span, 5, tstates);
                    for (int tst : tstates) {
                        const PostingView tpv = dict_.postings_at_state(tst);
                        for (uint16_t pk = 0; pk < tpv.count; ++pk) {
                            const auto& post = tpv.data[pk];
                            if (!(post.entry_flags & (kEntryAbbr | kEntryEnglish))) {
                                // Allow 1-char syllable completion or 2-char phrase completion (e.g. `wansh` -> `晚上`)
                                const auto& went = dict_.word_entry(post.word_id);
                                if (went.word_char_len <= 2) {
                                    PostingView one_pv{&post, 1, tpv.key_flags};
                                    add_posting_edges(i, n, trail_span, one_pv, -2.15f, false, false, trail_span);
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Context-aware N-best Viterbi Beam Search (beam_width = 8)
    struct WordStep {
        std::string word;
        std::string raw_key;
        uint16_t end_pos = 0;
        bool is_english = false;
    };
    struct Hypothesis {
        float score = 0.0f;
        int32_t last_wid = -1;
        std::vector<WordStep> words;
        std::vector<std::string> sylls;
    };

    std::vector<std::vector<Hypothesis>> beams(n + 1);
    Hypothesis init_h;
    init_h.score = 0.0f;
    init_h.last_wid = last_committed_wid_;
    beams[0].push_back(std::move(init_h));

    for (size_t i = 0; i < n; ++i) {
        if (beams[i].empty()) continue;
        for (const auto& cur : beams[i]) {
            const std::string_view prev_w_sv = cur.words.empty()
                ? std::string_view(last_committed_word_)
                : std::string_view(cur.words.back().word);

            for (const auto& edge : dag[i]) {
                if (edge.is_sep) {
                    beams[edge.to].push_back(cur);
                    continue;
                }

                float bg_bonus = 0.0f;
                if (cur.last_wid >= 0 && edge.word_id >= 0) {
                    float bi_lp = 0.0f;
                    if (dict_.lookup_bigram(static_cast<uint32_t>(cur.last_wid),
                                            static_cast<uint32_t>(edge.word_id), bi_lp)) {
                        bg_bonus = 4.25f + bi_lp; // Positive contextual transition gain
                    }
                }
                if (!prev_w_sv.empty()) {
                    bg_bonus += user_store_.get_bigram_boost(prev_w_sv, edge.word);
                }

                constexpr float kStepPenalty = -1.15f;
                Hypothesis nxt;
                nxt.score = cur.score + edge.score + bg_bonus + kStepPenalty;
                nxt.last_wid = edge.word_id;
                nxt.words = cur.words;
                nxt.words.push_back(WordStep{edge.word, edge.raw_key, edge.to, edge.is_english});
                nxt.sylls = cur.sylls;
                if (!edge.syll.empty()) nxt.sylls.push_back(edge.syll);
                beams[edge.to].push_back(std::move(nxt));
            }
        }

        // Prune & deduplicate beams downstream to maintain strict O(N * B) latency
        for (size_t pos = i + 1; pos <= n; ++pos) {
            if (beams[pos].size() > kBeamWidth * 2) {
                std::sort(beams[pos].begin(), beams[pos].end(), [](const Hypothesis& a, const Hypothesis& b) {
                    return a.score > b.score;
                });
                std::vector<Hypothesis> pruned;
                pruned.reserve(kBeamWidth);
                std::unordered_set<std::string> seen;
                for (auto& h : beams[pos]) {
                    std::string joined;
                    for (const auto& w : h.words) joined += w.word;
                    if (seen.insert(joined).second) {
                        pruned.push_back(std::move(h));
                        if (pruned.size() >= kBeamWidth) break;
                    }
                }
                beams[pos] = std::move(pruned);
            }
        }
    }

    std::sort(beams[n].begin(), beams[n].end(), [](const Hypothesis& a, const Hypothesis& b) {
        return a.score > b.score;
    });

    std::vector<Hypothesis> n_best;
    {
        std::unordered_set<std::string> seen_full;
        for (auto& h : beams[n]) {
            std::string joined;
            for (const auto& w : h.words) joined += w.word;
            if (!joined.empty() && seen_full.insert(joined).second) {
                n_best.push_back(std::move(h));
                if (n_best.size() >= kBeamWidth) break;
            }
        }
    }

    // 3. Assemble Unified Candidate List (Whole-Sentence + Partial Commit + Homophones + Modeless EN + Single Chars + OOV)
    struct ScoredCand {
        PKCandidateOut cand;
        float rank_score;
    };
    std::vector<ScoredCand> pool;
    std::unordered_set<std::string> seen_words;

    auto push_cand = [&](std::string_view word, std::string_view rk, uint16_t consumed,
                         float rscore, bool is_en = false) {
        if (word.empty()) return;
        std::string ws(word);
        if (!seen_words.insert(ws).second) return;
        PKCandidateOut out{};
        copy_to_cstr(word, out.word, sizeof(out.word));
        copy_to_cstr(rk, out.raw_key, sizeof(out.raw_key));
        out.consumed_keys = consumed;
        out.is_prediction = 0;
        out.is_english = is_en ? 1 : 0;
        out.score = rscore;
        pool.push_back(ScoredCand{out, rscore});
    };

    if (!n_best.empty()) {
        segmented_preview_.clear();
        for (size_t s = 0; s < n_best[0].sylls.size(); ++s) {
            if (s > 0) segmented_preview_.push_back('\'');
            segmented_preview_ += n_best[0].sylls[s];
        }

        std::string best_full;
        for (const auto& w : n_best[0].words) best_full += w.word;
        const bool best_is_en = (n_best[0].words.size() == 1 && n_best[0].words[0].is_english);
        const std::string best_rk = (n_best[0].words.size() == 1) ? n_best[0].words[0].raw_key : clean_full;
        push_cand(best_full, best_rk, static_cast<uint16_t>(n), 220.0f + n_best[0].score * 0.2f, best_is_en);

        // Partial Commit candidates (#2 first word, #3 first two words)
        const auto& top_words = n_best[0].words;
        if (top_words.size() >= 2) {
            push_cand(top_words[0].word, top_words[0].raw_key, top_words[0].end_pos, 204.0f, false);
        }
        if (top_words.size() >= 3) {
            std::string two_w = top_words[0].word + top_words[1].word;
            push_cand(two_w, raw_keys_.substr(0, top_words[1].end_pos), top_words[1].end_pos, 198.0f, false);
        }

        for (size_t idx = 1; idx < n_best.size() && idx < 6; ++idx) {
            std::string full_txt;
            for (const auto& w : n_best[idx].words) full_txt += w.word;
            const bool is_en = (n_best[idx].words.size() == 1 && n_best[idx].words[0].is_english);
            const std::string rk = (n_best[idx].words.size() == 1) ? n_best[idx].words[0].raw_key : clean_full;
            push_cand(full_txt, rk, static_cast<uint16_t>(n), 192.0f - static_cast<float>(idx) * 4.0f + n_best[idx].score * 0.1f, is_en);
        }
    }

    // Sync T9 top active syllable with N-best #1 decoding when user hasn't manually locked a filter syllable
    if (t9_enabled_ && locked_t9_syllable_.empty() && !n_best.empty() && !n_best[0].sylls.empty() && !t9_syllables_.empty()) {
        std::string_view s0 = n_best[0].sylls[0];
        const size_t ap = s0.find('\'');
        std::string first_syll(ap == std::string_view::npos ? s0 : s0.substr(0, ap));
        auto it = std::find(t9_syllables_.begin(), t9_syllables_.end(), first_syll);
        if (it != t9_syllables_.end() && it != t9_syllables_.begin()) {
            std::string chosen = std::move(*it);
            t9_syllables_.erase(it);
            t9_syllables_.insert(t9_syllables_.begin(), std::move(chosen));
        }
        selected_t9_index_ = 0;
    }

    // Full-span exact lookup (homophone phrases, modeless English, and abbreviations)
    if (t9_enabled_) {
        std::unordered_set<std::string> visited_t9_keys;
        for (const auto& e : dag[0]) {
            if (e.is_sep || e.to != n || e.raw_key.empty()) continue;
            if (!visited_t9_keys.insert(e.raw_key).second) continue;
            const PostingView tpv = dict_.exact_lookup(e.raw_key);
            for (uint16_t k = 0; k < tpv.count && k < 12; ++k) {
                const auto& post = tpv.data[k];
                if (post.entry_flags & kEntryAbbr) continue;
                const std::string_view w_sv = dict_.word_str(post.word_id);
                const bool is_en = (post.entry_flags & kEntryEnglish) != 0;
                if (!locked_t9_syllable_.empty()) {
                    std::string_view can_py(dict_.pinyin_cstr(post.word_id));
                    const size_t ap = can_py.find('\'');
                    std::string_view first_s = (ap == std::string_view::npos) ? can_py : can_py.substr(0, ap);
                    const bool match = (locked_t9_syllable_.size() == 1)
                        ? (!first_s.empty() && first_s[0] == locked_t9_syllable_[0])
                        : (first_s == locked_t9_syllable_);
                    if (!match) continue;
                }
                const float base_lp = dict_.unigram_logp(post.q_weight);
                const float u_boost = user_store_.get_decayed_boost(e.raw_key, w_sv) * 8.0f;
                const float rank = (is_en ? 155.0f : 184.0f) + base_lp * 1.5f - static_cast<float>(k) * 2.5f + u_boost;
                push_cand(w_sv, e.raw_key, static_cast<uint16_t>(n), rank, is_en);
            }
        }
    } else {
        std::string lookup_full = raw_keys_;
        if (shuangpin_enabled_) {
            std::string sp_full, sp_seg;
            if (algebra_.expand_xiaohe_span(raw_keys_, sp_full, sp_seg)) {
                lookup_full = sp_full;
            }
        }
        const PostingView full_pv = dict_.exact_lookup(lookup_full);
        for (uint16_t k = 0; k < full_pv.count; ++k) {
            const auto& post = full_pv.data[k];
            const std::string_view w_sv = dict_.word_str(post.word_id);
            const bool is_en = (post.entry_flags & kEntryEnglish) != 0;

            float bg_boost = 0.0f;
            if (last_committed_wid_ >= 0) {
                float blp = 0.0f;
                if (dict_.lookup_bigram(static_cast<uint32_t>(last_committed_wid_), post.word_id, blp)) {
                    bg_boost = (4.25f + blp) * 6.0f;
                }
            }
            if (!last_committed_word_.empty()) {
                bg_boost += user_store_.get_bigram_boost(last_committed_word_, w_sv) * 6.0f;
            }
            const float u_boost = user_store_.get_decayed_boost(lookup_full, w_sv) * 8.0f;

            // Parallel Modeless English scoring: promote clean English match if Chinese path is empty or fragmented single chars
            float base_rank = 186.0f - static_cast<float>(k) * 3.5f + bg_boost + u_boost;
            if (is_en) {
                const bool fragmented_cn = n_best.empty() || (
                    n_best[0].words.size() >= 2 &&
                    std::all_of(n_best[0].words.begin(), n_best[0].words.end(), [](const WordStep& ws) {
                        return utf8_codepoint_count(ws.word) == 1;
                    })
                );
                base_rank = fragmented_cn ? 228.0f : 172.0f;
            }
            push_cand(w_sv, lookup_full, static_cast<uint16_t>(n), base_rank, is_en);
        }
    }

    // Prefix completion (Ouyang 2017)
    if (!shuangpin_enabled_ && !t9_enabled_ && raw_keys_.find('\'') == std::string::npos && raw_keys_.size() >= 2) {
        std::vector<int> pref_states;
        dict_.prefix_collect(raw_keys_, 6, pref_states);
        for (size_t idx = 0; idx < pref_states.size(); ++idx) {
            const PostingView ppv = dict_.postings_at_state(pref_states[idx]);
            if (ppv.count > 0 && !(ppv.data[0].entry_flags & kEntryAbbr)) {
                push_cand(dict_.word_str(ppv.data[0].word_id), clean_full, static_cast<uint16_t>(n),
                          115.0f - static_cast<float>(idx) * 3.0f, false);
            }
        }
    }

    // First-syllable single-character candidates (supports Partial Commit by character & Single-Char drawer filter)
    if (!dag[0].empty()) {
        std::vector<const DagEdge*> first_edges;
        for (const auto& e : dag[0]) {
            if (!e.is_sep && utf8_codepoint_count(e.word) == 1) {
                first_edges.push_back(&e);
            }
        }
        std::sort(first_edges.begin(), first_edges.end(), [](const DagEdge* a, const DagEdge* b) {
            return a->score > b->score;
        });
        for (size_t idx = 0; idx < first_edges.size() && idx < 12; ++idx) {
            const auto* e = first_edges[idx];
            push_cand(e->word, e->raw_key, e->to, 95.0f - static_cast<float>(idx) * 1.5f, false);
        }
    }

    // Literal OOV fallback (only for letter keyboards, or when T9 has zero lexical matches)
    if (!t9_enabled_ || pool.empty()) {
        push_cand(clean_full, clean_full, static_cast<uint16_t>(n), 20.0f, true);
    }

    std::sort(pool.begin(), pool.end(), [](const ScoredCand& a, const ScoredCand& b) {
        return a.rank_score > b.rank_score;
    });
    if (pool.size() > 36) pool.resize(36);

    candidates_.reserve(pool.size());
    for (const auto& sc : pool) {
        candidates_.push_back(sc.cand);
    }
}

} // namespace purekey

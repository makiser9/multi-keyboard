#include "purekey_engine.h"
#include "viterbi_decoder.hpp"

#include <algorithm>
#include <cstring>
#include <new>

struct PKEngine {
    purekey::ViterbiDecoder decoder;
};

extern "C" {

PKEngine* pk_engine_create(void) {
    return new (std::nothrow) PKEngine();
}

void pk_engine_destroy(PKEngine* engine) {
    delete engine;
}

bool pk_engine_open_mmap(PKEngine* engine, const char* pkdict_path, bool verify_crc) {
    if (!engine || !pkdict_path) return false;
    return engine->decoder.open_mmap(pkdict_path, verify_crc);
}

bool pk_engine_open_user_store(PKEngine* engine, const char* wal_path) {
    if (!engine || !wal_path) return false;
    return engine->decoder.open_user_store(wal_path);
}

void pk_engine_set_shuangpin(PKEngine* engine, bool enabled) {
    if (engine) engine->decoder.set_shuangpin(enabled);
}

void pk_engine_set_t9(PKEngine* engine, bool enabled) {
    if (engine) engine->decoder.set_t9(enabled);
}

void pk_engine_set_fuzzy(PKEngine* engine, bool enabled) {
    if (engine) engine->decoder.set_fuzzy(enabled);
}

void pk_engine_set_learning_enabled(PKEngine* engine, bool enabled) {
    if (engine) engine->decoder.set_learning_enabled(enabled);
}

void pk_engine_set_context(PKEngine* engine, const char* prev_word_utf8) {
    if (!engine) return;
    engine->decoder.set_context(prev_word_utf8 ? std::string_view(prev_word_utf8) : std::string_view{});
}

size_t pk_engine_t9_syllable_count(const PKEngine* engine) {
    return engine ? engine->decoder.t9_syllable_count() : 0;
}

const char* pk_engine_get_t9_syllable(const PKEngine* engine, size_t index) {
    return engine ? engine->decoder.get_t9_syllable(index) : "";
}

bool pk_engine_select_t9_syllable(PKEngine* engine, size_t index) {
    return engine ? engine->decoder.select_t9_syllable(index) : false;
}

int32_t pk_engine_selected_t9_syllable_index(const PKEngine* engine) {
    return engine ? engine->decoder.selected_t9_syllable_index() : 0;
}

void pk_engine_push_key(
    PKEngine* engine,
    char key,
    float norm_x,
    float norm_y,
    float key_w,
    float key_h
) {
    if (engine) engine->decoder.push_key(key, norm_x, norm_y, key_w, key_h);
}

bool pk_engine_backspace(PKEngine* engine) {
    return engine ? engine->decoder.backspace() : false;
}

void pk_engine_reset(PKEngine* engine) {
    if (engine) engine->decoder.reset();
}

size_t pk_engine_candidate_count(const PKEngine* engine) {
    return engine ? engine->decoder.candidate_count() : 0;
}

bool pk_engine_get_candidate(const PKEngine* engine, size_t index, PKCandidateOut* out) {
    if (!engine || !out) return false;
    return engine->decoder.get_candidate(index, *out);
}

const char* pk_engine_segmented_pinyin(const PKEngine* engine) {
    return engine ? engine->decoder.segmented_pinyin() : "";
}

const char* pk_engine_raw_pinyin(const PKEngine* engine) {
    return engine ? engine->decoder.raw_pinyin() : "";
}

size_t pk_engine_select_candidate(
    PKEngine* engine,
    size_t index,
    char* committed_buf,
    size_t buf_cap
) {
    if (!engine) return 0;
    return engine->decoder.select_candidate(index, committed_buf, buf_cap);
}

size_t pk_engine_import_tsv(PKEngine* engine, const char* tsv_utf8) {
    if (!engine || !tsv_utf8) return 0;
    return engine->decoder.import_tsv(tsv_utf8);
}

size_t pk_engine_learn_text(PKEngine* engine, const char* utf8_text) {
    if (!engine || !utf8_text) return 0;
    return engine->decoder.learn_text(utf8_text);
}

size_t pk_engine_export_tsv(const PKEngine* engine, char* out_buf, size_t buf_cap) {
    if (!engine) return 0;
    const std::string snap = engine->decoder.export_tsv();
    if (out_buf && buf_cap > 0) {
        const size_t n = std::min(snap.size(), buf_cap - 1);
        if (n > 0) std::memcpy(out_buf, snap.data(), n);
        out_buf[n] = '\0';
    }
    return snap.size();
}

void pk_engine_clear_user_dict(PKEngine* engine) {
    if (engine) engine->decoder.clear_user_dict();
}

void pk_engine_get_stats(const PKEngine* engine, PKEngineStats* out_stats) {
    if (engine && out_stats) engine->decoder.fill_stats(*out_stats);
}

} // extern "C"

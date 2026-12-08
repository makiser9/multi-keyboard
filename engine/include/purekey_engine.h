#ifndef PUREKEY_ENGINE_H
#define PUREKEY_ENGINE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PKEngine PKEngine;

typedef struct PKCandidateOut {
    char word[96];          /* Null-terminated UTF-8 surface string */
    char raw_key[64];       /* Canonical lookup Pinyin key */
    uint16_t consumed_keys; /* Prefix keystrokes consumed upon Partial Commit */
    uint8_t is_prediction;  /* 1 if zero-input 2-gram next-word prediction */
    uint8_t is_english;     /* 1 if parallel modeless English candidate */
    float score;            /* Combined log-probability & spatial score */
} PKCandidateOut;

typedef struct PKEngineStats {
    uint64_t mapped_dict_bytes; /* Clean read-only mmap size (0 KB dirty RAM) */
    uint32_t trie_states;
    uint32_t word_count;
    uint32_t bigram_count;
    uint32_t user_learned_count;
    uint32_t user_custom_count;
    double cold_start_ms;
} PKEngineStats;

/* Lifecycle & Storage (POSIX mmap zero-copy mount) */
PKEngine* pk_engine_create(void);
void pk_engine_destroy(PKEngine* engine);

bool pk_engine_open_mmap(PKEngine* engine, const char* pkdict_path, bool verify_crc);
bool pk_engine_open_user_store(PKEngine* engine, const char* wal_path);

/* Runtime Preferences (Zero dictionary bloat) */
void pk_engine_set_shuangpin(PKEngine* engine, bool enabled);
void pk_engine_set_fuzzy(PKEngine* engine, bool enabled);
void pk_engine_set_learning_enabled(PKEngine* engine, bool enabled);
void pk_engine_set_context(PKEngine* engine, const char* prev_word_utf8);

/* Nine-key (T9) mode: push '2'..'9' for letter keys and '\'' for the syllable separator (key 1).
 * Switching modes discards the pending composition. */
void pk_engine_set_t9(PKEngine* engine, bool enabled);

/* Syllable choices for the first unresolved digit run (longest first, e.g. "96" -> wo, yo, w, x, y, z).
 * The returned pointer stays valid until the next mutating call. */
size_t pk_engine_t9_option_count(const PKEngine* engine);
const char* pk_engine_t9_option(const PKEngine* engine, size_t index);

/* Locks that syllable in place of its digits. Backspace on a locked syllable unlocks it first. */
bool pk_engine_t9_select_option(PKEngine* engine, size_t index);

/* Keystroke & Normalized Touch Input:
 * Pass norm_x < 0 or norm_y < 0 when typing from a physical keyboard without touch coordinates.
 * Pass norm_x, norm_y in [0.0, 1.0] across the 26-key alpha plane for 2D Gaussian touch decoding.
 */
void pk_engine_push_key(
    PKEngine* engine,
    char key,
    float norm_x,
    float norm_y,
    float key_w,
    float key_h
);

bool pk_engine_backspace(PKEngine* engine);
void pk_engine_reset(PKEngine* engine);

/* Candidate Inspection & Partial Commit */
size_t pk_engine_candidate_count(const PKEngine* engine);
bool pk_engine_get_candidate(const PKEngine* engine, size_t index, PKCandidateOut* out);
const char* pk_engine_segmented_pinyin(const PKEngine* engine);
const char* pk_engine_raw_pinyin(const PKEngine* engine);

/* Commits candidate at `index`. If `consumed_keys < raw_pinyin_len`, performs Partial Commit
 * and automatically re-decodes the remaining unconsumed syllable suffix!
 * Returns number of UTF-8 bytes written to `committed_buf` (excluding null terminator).
 */
size_t pk_engine_select_candidate(
    PKEngine* engine,
    size_t index,
    char* committed_buf,
    size_t buf_cap
);

/* Local Dynamic Lexicon & TSV Snapshot Closed-Loop */
size_t pk_engine_import_tsv(PKEngine* engine, const char* tsv_utf8);
size_t pk_engine_export_tsv(const PKEngine* engine, char* out_buf, size_t buf_cap);
void pk_engine_clear_user_dict(PKEngine* engine);
void pk_engine_get_stats(const PKEngine* engine, PKEngineStats* out_stats);

#ifdef __cplusplus
}
#endif

#endif /* PUREKEY_ENGINE_H */

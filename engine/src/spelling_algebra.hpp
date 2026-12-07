#pragma once

#include <array>
#include <cstddef>
#include <string>
#include <string_view>
#include <vector>

namespace purekey {

struct KeyAlt {
    char key = 0;
    float logp_penalty = 0.0f;
};

struct TouchKeySample {
    char pressed_key = 0;
    std::array<KeyAlt, 4> alts{};
    size_t alt_count = 0;
};

struct FuzzyVariant {
    std::string key;
    float penalty = 0.0f;
};

class SpellingAlgebra {
public:
    SpellingAlgebra();

    // Goodman et al. (IUI 2002) 2D Gaussian spatial key likelihood:
    // log P(x, y | k) = -((x - cx)^2 + (y - cy)^2) / (2 * sigma^2)
    TouchKeySample evaluate_touch(
        char pressed_key,
        float norm_x,
        float norm_y,
        float key_w,
        float key_h
    ) const noexcept;

    // librime Spelling Algebra: z/zh, c/ch, s/sh, n/l, in/ing, en/eng, an/ang
    void generate_fuzzy_variants(std::string_view seg, std::vector<FuzzyVariant>& out) const;

    // Xiaohe Shuangpin (小鹤双拼) zero-dictionary-bloat syllable expansion
    bool expand_xiaohe_span(
        std::string_view sp_span,
        std::string& out_full_pinyin,
        std::string& out_segmented_pinyin
    ) const;

    std::string_view xiaohe_initial_prefix(char single_key) const noexcept;

    // Lookup key center in normalized [0, 1] x [0, 1] 26-key space (helpful for tests & iOS touch mapping)
    static bool key_center(char key, float& out_cx, float& out_cy) noexcept;

    // T9 9-key Pinyin digit <-> letter algebra & dynamic syllable filter list
    static std::string_view t9_letters(char digit) noexcept;
    static char t9_digit_for_letter(char ch) noexcept;
    static bool matches_t9_digits(std::string_view pinyin, std::string_view digits) noexcept;
    void collect_t9_prefix_syllables(std::string_view digits, std::vector<std::string>& out) const;

private:
    // 26*26 flat lookup table: (c1 - 'a') * 26 + (c2 - 'a') -> full Mandarin syllable (or empty)
    std::array<std::string, 676> xiaohe_pair_table_{};
};

} // namespace purekey

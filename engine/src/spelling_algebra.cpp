#include "spelling_algebra.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace purekey {

namespace {

struct KeyCoord {
    char key;
    float cx;
    float cy;
};

// Normalized 26-key iOS layout coordinates in [0.0, 1.0] x [0.0, 1.0]
constexpr KeyCoord kQwertyCoords[26] = {
    // Row 0: q..p (10 keys, y = 0.1667)
    {'q', 0.05f, 0.1667f}, {'w', 0.15f, 0.1667f}, {'e', 0.25f, 0.1667f}, {'r', 0.35f, 0.1667f}, {'t', 0.45f, 0.1667f},
    {'y', 0.55f, 0.1667f}, {'u', 0.65f, 0.1667f}, {'i', 0.75f, 0.1667f}, {'o', 0.85f, 0.1667f}, {'p', 0.95f, 0.1667f},
    // Row 1: a..l (9 keys, indented by 0.05, y = 0.5000)
    {'a', 0.10f, 0.5000f}, {'s', 0.20f, 0.5000f}, {'d', 0.30f, 0.5000f}, {'f', 0.40f, 0.5000f}, {'g', 0.50f, 0.5000f},
    {'h', 0.60f, 0.5000f}, {'j', 0.70f, 0.5000f}, {'k', 0.80f, 0.5000f}, {'l', 0.90f, 0.5000f},
    // Row 2: z..m (7 keys, indented by 0.15, y = 0.8333)
    {'z', 0.20f, 0.8333f}, {'x', 0.30f, 0.8333f}, {'c', 0.40f, 0.8333f}, {'v', 0.50f, 0.8333f},
    {'b', 0.60f, 0.8333f}, {'n', 0.70f, 0.8333f}, {'m', 0.80f, 0.8333f},
};

constexpr const char* kStandardSyllables[] = {
    "a","ai","an","ang","ao",
    "ba","bai","ban","bang","bao","bei","ben","beng","bi","bian","biao","bie","bin","bing","bo","bu",
    "ca","cai","can","cang","cao","ce","cen","ceng","cha","chai","chan","chang","chao","che","chen","cheng","chi","chong","chou","chu","chua","chuai","chuan","chuang","chui","chun","chuo","ci","cong","cou","cu","cuan","cui","cun","cuo",
    "da","dai","dan","dang","dao","de","dei","den","deng","di","dia","dian","diao","die","ding","diu","dong","dou","du","duan","dui","dun","duo",
    "e","ei","en","eng","er",
    "fa","fan","fang","fei","fen","feng","fiao","fo","fou","fu",
    "ga","gai","gan","gang","gao","ge","gei","gen","geng","gong","gou","gu","gua","guai","guan","guang","gui","gun","guo",
    "ha","hai","han","hang","hao","he","hei","hen","heng","hong","hou","hu","hua","huai","huan","huang","hui","hun","huo",
    "ji","jia","jian","jiang","jiao","jie","jin","jing","jiong","jiu","ju","juan","jue","jun",
    "ka","kai","kan","kang","kao","ke","kei","ken","keng","kong","kou","ku","kua","kuai","kuan","kuang","kui","kun","kuo",
    "la","lai","lan","lang","lao","le","lei","leng","li","lia","lian","liang","liao","lie","lin","ling","liu","lo","long","lou","lu","luan","lue","lun","luo","lv",
    "ma","mai","man","mang","mao","me","mei","men","meng","mi","mian","miao","mie","min","ming","miu","mo","mou","mu",
    "na","nai","nan","nang","nao","ne","nei","nen","neng","ni","nian","niang","niao","nie","nin","ning","niu","nong","nou","nu","nuan","nue","nuo","nv",
    "o","ou",
    "pa","pai","pan","pang","pao","pei","pen","peng","pi","pian","piao","pie","pin","ping","po","pou","pu",
    "qi","qia","qian","qiang","qiao","qie","qin","qing","qiong","qiu","qu","quan","que","qun",
    "ran","rang","rao","re","ren","reng","ri","rong","rou","ru","rua","ruan","rui","run","ruo",
    "sa","sai","san","sang","sao","se","sen","seng","sha","shai","shan","shang","shao","she","shei","shen","sheng","shi","shou","shu","shua","shuai","shuan","shuang","shui","shun","shuo","si","song","sou","su","suan","sui","sun","suo",
    "ta","tai","tan","tang","tao","te","tei","teng","ti","tian","tiao","tie","ting","tong","tou","tu","tuan","tui","tun","tuo",
    "wa","wai","wan","wang","wei","wen","weng","wo","wu",
    "xi","xia","xian","xiang","xiao","xie","xin","xing","xiong","xiu","xu","xuan","xue","xun",
    "ya","yan","yang","yao","ye","yi","yin","ying","yo","yong","you","yu","yuan","yue","yun",
    "za","zai","zan","zang","zao","ze","zei","zen","zeng","zha","zhai","zhan","zhang","zhao","zhe","zhei","zhen","zheng","zhi","zhong","zhou","zhu","zhua","zhuai","zhuan","zhuang","zhui","zhun","zhuo","zi","zong","zou","zu","zuan","zui","zun","zuo"
};

char xiaohe_final_key(std::string_view fin) noexcept {
    if (fin == "a") return 'a';
    if (fin == "o" || fin == "uo") return 'o';
    if (fin == "e") return 'e';
    if (fin == "i") return 'i';
    if (fin == "u") return 'u';
    if (fin == "v" || fin == "ui") return 'v';
    if (fin == "ai") return 'd';
    if (fin == "ei") return 'w';
    if (fin == "ao") return 'c';
    if (fin == "ou") return 'z';
    if (fin == "iu") return 'q';
    if (fin == "ie") return 'p';
    if (fin == "ue" || fin == "ve") return 't';
    if (fin == "an") return 'j';
    if (fin == "en") return 'f';
    if (fin == "in") return 'b';
    if (fin == "un") return 'y';
    if (fin == "ang") return 'h';
    if (fin == "eng") return 'g';
    if (fin == "ing" || fin == "uai") return 'k';
    if (fin == "ong" || fin == "iong") return 's';
    if (fin == "ia" || fin == "ua") return 'x';
    if (fin == "iao") return 'n';
    if (fin == "ian") return 'm';
    if (fin == "iang" || fin == "uang") return 'l';
    if (fin == "uan") return 'r';
    return 0;
}

} // namespace

SpellingAlgebra::SpellingAlgebra() {
    auto register_pair = [this](char c1, char c2, const char* syll) {
        if (c1 < 'a' || c1 > 'z' || c2 < 'a' || c2 > 'z') return;
        const size_t idx = static_cast<size_t>(c1 - 'a') * 26 + static_cast<size_t>(c2 - 'a');
        if (xiaohe_pair_table_[idx].empty()) {
            xiaohe_pair_table_[idx] = syll;
        }
    };

    for (const char* raw : kStandardSyllables) {
        std::string_view s(raw);
        if (s[0] == 'a' || s[0] == 'e' || s[0] == 'o') {
            if (s.size() == 1) {
                register_pair(s[0], s[0], raw);
            } else if (s.size() == 2) {
                register_pair(s[0], s[1], raw);
            } else if (s == "ang") {
                register_pair('a', 'h', raw);
            } else if (s == "eng") {
                register_pair('e', 'g', raw);
            }
            continue;
        }

        char init_k = 0;
        std::string_view fin;
        if (s.substr(0, 2) == "zh") { init_k = 'v'; fin = s.substr(2); }
        else if (s.substr(0, 2) == "ch") { init_k = 'i'; fin = s.substr(2); }
        else if (s.substr(0, 2) == "sh") { init_k = 'u'; fin = s.substr(2); }
        else { init_k = s[0]; fin = s.substr(1); }

        const char fk = xiaohe_final_key(fin);
        if (fk != 0) {
            register_pair(init_k, fk, raw);
        }
        if ((init_k == 'j' || init_k == 'q' || init_k == 'x' || init_k == 'y') && fin == "u") {
            register_pair(init_k, 'v', raw);
        }
    }
}

bool SpellingAlgebra::key_center(char key, float& out_cx, float& out_cy) noexcept {
    if (key >= 'A' && key <= 'Z') key = static_cast<char>(key - 'A' + 'a');
    for (const auto& kc : kQwertyCoords) {
        if (kc.key == key) {
            out_cx = kc.cx;
            out_cy = kc.cy;
            return true;
        }
    }
    return false;
}

TouchKeySample SpellingAlgebra::evaluate_touch(
    char pressed_key,
    float norm_x,
    float norm_y,
    float key_w,
    float key_h
) const noexcept {
    TouchKeySample sample;
    if (pressed_key >= 'A' && pressed_key <= 'Z') {
        pressed_key = static_cast<char>(pressed_key - 'A' + 'a');
    }
    sample.pressed_key = pressed_key;

    if (pressed_key == '\'') {
        sample.alts[0] = KeyAlt{'\'', 0.0f};
        sample.alt_count = 1;
        return sample;
    }

    float tx = norm_x;
    float ty = norm_y;
    const bool has_real_touch = (norm_x >= 0.0f && norm_y >= 0.0f);
    if (!has_real_touch) {
        // Use ideal key center when typed on hardware keyboard, computing exact 2D Gaussian neighbor priors
        if (!key_center(pressed_key, tx, ty)) {
            sample.alts[0] = KeyAlt{pressed_key, 0.0f};
            sample.alt_count = 1;
            return sample;
        }
    }

    const float sigma_x = (key_w > 0.01f ? key_w : 0.10f) * (has_real_touch ? 0.62f : 0.56f);
    const float sigma_y = (key_h > 0.01f ? key_h : 0.333f) * (has_real_touch ? 0.62f : 0.56f);

    struct ScoredKey {
        char key;
        float log_p;
    };
    ScoredKey cands[26];
    size_t cand_n = 0;

    for (const auto& kc : kQwertyCoords) {
        const float dx = (tx - kc.cx) / sigma_x;
        const float dy = (ty - kc.cy) / sigma_y;
        const float d2 = dx * dx + dy * dy;
        if (d2 <= 6.2f || kc.key == pressed_key) {
            cands[cand_n++] = ScoredKey{kc.key, -0.5f * d2};
        }
    }

    std::sort(cands, cands + cand_n, [](const ScoredKey& a, const ScoredKey& b) {
        return a.log_p > b.log_p;
    });

    const float best_lp = cand_n > 0 ? cands[0].log_p : 0.0f;
    const size_t keep = std::min<size_t>(cand_n, 4);
    for (size_t i = 0; i < keep; ++i) {
        float pen = cands[i].log_p - best_lp;
        if (!has_real_touch && cands[i].key != pressed_key) {
            pen = std::max(-2.15f, pen);
        } else {
            pen = std::max(-2.75f, pen);
        }
        sample.alts[i] = KeyAlt{cands[i].key, pen};
    }
    sample.alt_count = keep;
    return sample;
}

void SpellingAlgebra::generate_fuzzy_variants(std::string_view seg, std::vector<FuzzyVariant>& out) const {
    out.clear();
    if (seg.size() < 2 || seg.size() > 12 || seg.find('\'') != std::string_view::npos) return;

    auto push_unique = [&out, seg](std::string v, float pen) {
        if (v == seg) return;
        for (const auto& existing : out) {
            if (existing.key == v) return;
        }
        out.push_back(FuzzyVariant{std::move(v), pen});
    };

    // Initial fuzzy rules: z<->zh, c<->ch, s<->sh, n<->l, hu<->fu
    std::vector<std::pair<std::string, float>> init_vars;
    if (seg.substr(0, 2) == "zh") init_vars.emplace_back("z" + std::string(seg.substr(2)), -1.25f);
    else if (seg[0] == 'z')       init_vars.emplace_back("zh" + std::string(seg.substr(1)), -1.25f);
    if (seg.substr(0, 2) == "ch") init_vars.emplace_back("c" + std::string(seg.substr(2)), -1.25f);
    else if (seg[0] == 'c')       init_vars.emplace_back("ch" + std::string(seg.substr(1)), -1.25f);
    if (seg.substr(0, 2) == "sh") init_vars.emplace_back("s" + std::string(seg.substr(2)), -1.25f);
    else if (seg[0] == 's')       init_vars.emplace_back("sh" + std::string(seg.substr(1)), -1.25f);
    if (seg[0] == 'n')            init_vars.emplace_back("l" + std::string(seg.substr(1)), -1.40f);
    else if (seg[0] == 'l')       init_vars.emplace_back("n" + std::string(seg.substr(1)), -1.40f);
    if (seg.substr(0, 2) == "hu") init_vars.emplace_back("fu" + std::string(seg.substr(2)), -1.55f);
    else if (seg.substr(0, 2) == "fu") init_vars.emplace_back("hu" + std::string(seg.substr(2)), -1.55f);

    for (const auto& iv : init_vars) {
        push_unique(iv.first, iv.second);
    }

    // Final fuzzy helper: in<->ing, en<->eng, an<->ang (including ian<->iang, uan<->uang)
    auto apply_final_fuzzy = [&](std::string_view base, float base_pen) {
        const size_t n = base.size();
        if (n >= 3 && base.substr(n - 3) == "ing") push_unique(std::string(base.substr(0, n - 3)) + "in", base_pen - 1.10f);
        else if (n >= 2 && base.substr(n - 2) == "in") push_unique(std::string(base) + "g", base_pen - 1.10f);
        if (n >= 3 && base.substr(n - 3) == "eng") push_unique(std::string(base.substr(0, n - 3)) + "en", base_pen - 1.10f);
        else if (n >= 2 && base.substr(n - 2) == "en") push_unique(std::string(base) + "g", base_pen - 1.10f);
        if (n >= 3 && base.substr(n - 3) == "ang") push_unique(std::string(base.substr(0, n - 3)) + "an", base_pen - 1.10f);
        else if (n >= 2 && base.substr(n - 2) == "an") push_unique(std::string(base) + "g", base_pen - 1.10f);
    };

    apply_final_fuzzy(seg, 0.0f);
    // Compound initial + final fuzzy variants (e.g. zang <-> zhang <-> zan, cen <-> cheng, sen <-> sheng)
    for (const auto& iv : init_vars) {
        apply_final_fuzzy(iv.first, iv.second);
    }
}

bool SpellingAlgebra::expand_xiaohe_span(
    std::string_view sp_span,
    std::string& out_full_pinyin,
    std::string& out_segmented_pinyin
) const {
    out_full_pinyin.clear();
    out_segmented_pinyin.clear();
    if (sp_span.size() < 2 || (sp_span.size() % 2) != 0) return false;

    for (size_t k = 0; k < sp_span.size(); k += 2) {
        char c1 = sp_span[k];
        char c2 = sp_span[k + 1];
        if (c1 >= 'A' && c1 <= 'Z') c1 = static_cast<char>(c1 - 'A' + 'a');
        if (c2 >= 'A' && c2 <= 'Z') c2 = static_cast<char>(c2 - 'A' + 'a');
        if (c1 < 'a' || c1 > 'z' || c2 < 'a' || c2 > 'z') return false;

        const std::string& syll = xiaohe_pair_table_[static_cast<size_t>(c1 - 'a') * 26 + static_cast<size_t>(c2 - 'a')];
        if (syll.empty()) return false;
        out_full_pinyin += syll;
        if (!out_segmented_pinyin.empty()) out_segmented_pinyin.push_back('\'');
        out_segmented_pinyin += syll;
    }
    return true;
}

std::string_view SpellingAlgebra::xiaohe_initial_prefix(char single_key) const noexcept {
    if (single_key >= 'A' && single_key <= 'Z') {
        single_key = static_cast<char>(single_key - 'A' + 'a');
    }
    if (single_key == 'v') return "zh";
    if (single_key == 'i') return "ch";
    if (single_key == 'u') return "sh";
    static const char kAlpha[26][2] = {
        "a","b","c","d","e","f","g","h","i","j","k","l","m",
        "n","o","p","q","r","s","t","u","v","w","x","y","z"
    };
    if (single_key >= 'a' && single_key <= 'z') {
        return std::string_view(kAlpha[single_key - 'a'], 1);
    }
    return {};
}

std::string_view SpellingAlgebra::t9_letters(char digit) noexcept {
    switch (digit) {
        case '2': return "abc";
        case '3': return "def";
        case '4': return "ghi";
        case '5': return "jkl";
        case '6': return "mno";
        case '7': return "pqrs";
        case '8': return "tuv";
        case '9': return "wxyz";
        default:  return {};
    }
}

char SpellingAlgebra::t9_digit_for_letter(char ch) noexcept {
    if (ch >= 'A' && ch <= 'Z') ch = static_cast<char>(ch - 'A' + 'a');
    switch (ch) {
        case 'a': case 'b': case 'c': return '2';
        case 'd': case 'e': case 'f': return '3';
        case 'g': case 'h': case 'i': return '4';
        case 'j': case 'k': case 'l': return '5';
        case 'm': case 'n': case 'o': return '6';
        case 'p': case 'q': case 'r': case 's': return '7';
        case 't': case 'u': case 'v': return '8';
        case 'w': case 'x': case 'y': case 'z': return '9';
        default: return 0;
    }
}

bool SpellingAlgebra::matches_t9_digits(std::string_view pinyin, std::string_view digits) noexcept {
    if (pinyin.size() != digits.size()) return false;
    for (size_t i = 0; i < pinyin.size(); ++i) {
        const char d = digits[i];
        const char p = pinyin[i];
        if (d >= '2' && d <= '9') {
            if (t9_digit_for_letter(p) != d) return false;
        } else {
            char low = (d >= 'A' && d <= 'Z') ? static_cast<char>(d - 'A' + 'a') : d;
            if (p != low) return false;
        }
    }
    return true;
}

void SpellingAlgebra::collect_t9_prefix_syllables(std::string_view digits, std::vector<std::string>& out) const {
    out.clear();
    if (digits.empty()) return;
    size_t sep = digits.find('\'');
    std::string_view pref = digits.substr(0, sep == std::string_view::npos ? digits.size() : sep);
    if (pref.empty()) return;
    if (pref.size() > 6) pref = pref.substr(0, 6);

    bool covered_initial[26]{};
    for (size_t len = pref.size(); len >= 1; --len) {
        std::string_view sub = pref.substr(0, len);
        for (const char* raw : kStandardSyllables) {
            std::string_view s(raw);
            if (s.size() == len && matches_t9_digits(s, sub)) {
                out.emplace_back(s);
                if (s[0] >= 'a' && s[0] <= 'z') {
                    covered_initial[s[0] - 'a'] = true;
                }
            }
        }
        if (len == 1) break;
    }

    // Append uncovered valid Mandarin initial consonants on short 1-2 digit inputs (e.g. 9-3 -> ["ye","ze","w","x"], 5 -> ["j","k","l"])
    if (pref.size() <= 2) {
        std::string_view first_letters = (pref[0] >= '2' && pref[0] <= '9')
            ? t9_letters(pref[0])
            : std::string_view(pref.data(), 1);
        for (char c : first_letters) {
            char low = (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c;
            if (low < 'a' || low > 'z') continue;
            if (low == 'i' || low == 'u' || low == 'v') continue;
            if (!covered_initial[low - 'a']) {
                out.emplace_back(1, low);
                covered_initial[low - 'a'] = true;
            }
        }
    }
}

} // namespace purekey

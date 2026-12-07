import UIKit

// MARK: - 1. Emoji, Kaomoji & Post-Commit Associations Catalog

public struct ClickTypeEmojiCategory {
    public let id: String
    public let title: String
    public let tabIcon: String
    public let items: [String]
}

public enum ClickTypeEmojiCatalog {
    public static let kaomojis: [String] = [
        "(๑•̀ㅂ•́)و✧", "(≧▽≦)", "(｡•̀ᴗ-)✧", "(*´▽｀)ノノ", "( ´▽｀)",
        "✧٩(ˊωˋ*)و✧", "(つ´ω`)つ", "(｡･ω･｡)ﾉ♡", "¯\\_(ツ)_/¯", "(╬▔皿▔)╯",
        "(ಥ_ಥ)", "( ´_ゝ`)", "(°∀°)ﾉ", "(*^▽^*)", "(˘▾˘~)", "( •̀ ω •́ )✧"
    ]

    public static func categories(recent: [String]) -> [ClickTypeEmojiCategory] {
        let rec = recent.isEmpty ? ["😀","😂","✌️","😄","👍","❤️","🥹","🎉","🔥","🙏","✨","🤔"] : recent
        return [
            ClickTypeEmojiCategory(id: "recent_custom", title: "最近与颜文字", tabIcon: "sparkles", items: rec + kaomojis),
            ClickTypeEmojiCategory(id: "faces", title: "表情符号与人物", tabIcon: "face.smiling", items: [
                "😀","😃","😄","😁","😆","😅","🤣","😂","🙂","🙃","😉","😊","😇","🥰","😍","🤩",
                "😘","😗","😚","😙","🥲","😋","😛","😜","🤪","😝","🤑","🤗","🤭","🫢","🫣","🤫",
                "🤔","🫡","🤐","🤨","😐","😑","😶","🫥","😏","😒","🙄","😬","😮‍💨","🤥","😌","😔",
                "😪","🤤","😴","😷","🤒","🤕","🤢","🤮","🤧","🥵","🥶","🥴","😵","🤯","🤠","🥳",
                "🥸","😎","🤓","🧐","😕","🫤","😟","🙁","☹️","😮","😯","😲","😳","🥺","🥹","😦",
                "😧","😨","😰","😥","😢","😭","😱","😖","😣","😞","😓","😩","😫","🥱","😤","😡",
                "👋","🤚","🖐️","✋","🖖","🫱","🫲","🫳","🫴","👌","🤌","🤏","✌️","🤞","🫰","🤟",
                "🤘","🤙","👈","👉","👆","🖕","👇","☝️","🫵","👍","👎","✊","👊","🤛","🤜","👏",
                "🙌","🫶","👐","🤲","🤝","🙏","✍️","💅","🤳","💪","🧠","👀","🫡","🙇","🙋","🤷"
            ]),
            ClickTypeEmojiCategory(id: "nature", title: "动物与自然", tabIcon: "leaf", items: [
                "🐶","🐱","🐭","🐹","🐰","🦊","🐻","🐼","🐻‍❄️","🐨","🐯","🦁","🐮","🐷","🐸","🐵",
                "🙈","🙉","🙊","🐔","🐧","🐦","🐤","🦆","🦅","🦉","🦇","🐺","🐗","🐴","🦄","🐝",
                "🦋","🐌","🐞","🐢","🐍","🐙","🦑","🦐","🦞","🦀","🐡","🐠","🐟","🐬","🐳","🦈",
                "🌸","💮","🪷","🏵️","🌹","🥀","🌺","🌻","🌼","🌷","🌱","🪴","🌲","🌳","🌴","🌵",
                "🌾","🌿","☘️","🍀","🍁","🍂","🍃","🍄","☀️","🌤️","⛅","🌧️","⛈️","❄️","🌈","🌙"
            ]),
            ClickTypeEmojiCategory(id: "food", title: "美食与饮品", tabIcon: "cup.and.saucer", items: [
                "🍎","🍐","🍊","🍋","🍌","🍉","🍇","🍓","🫐","🍈","🍒","🍑","🥭","🍍","🥥","🥝",
                "🍅","🍆","🥑","🥦","🥬","🥒","🌶️","🫑","🌽","🥕","🧄","🧅","🥔","🍠","🥐","🥯",
                "🍞","🥖","🥨","🧀","🥚","🍳","🥞","🧇","🥓","🥩","🍗","🍖","🌭","🍔","🍟","🍕",
                "🥪","🌮","🌯","🫔","🥗","🥘","🫕","🍝","🍜","🍲","🍛","🍣","🍱","🥟","🦪","🍤",
                "🍙","🍚","🍘","🍥","🥠","🥮","🍢","🍡","🍧","🍨","🍦","🥧","🧁","🍰","🎂","🍮",
                "🍭","🍬","🍫","🍿","🍩","🍪","🌰","🥜","☕","🍵","🧋","🧃","🥛","🍺","🍻","🥂"
            ]),
            ClickTypeEmojiCategory(id: "activities", title: "活动与运动", tabIcon: "soccerball", items: [
                "⚽","🏀","🏈","⚾","🥎","🎾","🏐","🏉","🥏","🎱","🪀","🏓","🏸","🏒","🥊","🥋",
                "⛳","⛸️","🎣","🤿","🎽","🎿","🛷","🥌","🎯","🪁","🎮","🕹️","🎰","🎲","🧩","🧸",
                "🪅","🪩","🎭","🎨","🧵","🧶","🎼","🎹","🥁","🎷","🎺","🎸","🪕","🎻","🎬","🎤",
                "🎧","🏆","🥇","🥈","🥉","🏅","🎖️","🏵️","🎗️","🎫","🎟️","🎪","🎉","🎊","🎈","🎁"
            ]),
            ClickTypeEmojiCategory(id: "travel", title: "旅行与地点", tabIcon: "airplane", items: [
                "🚗","🚕","🚙","🚌","🚎","🏎️","🚓","🚑","🚒","🚐","🛻","🚚","🚛","🚜","🛵","🏍️",
                "🚲","🛴","🚨","🚔","🚍","🚘","🚖","🚡","🚠","🚟","🚃","🚋","🚞","🚝","🚄","🚅",
                "🚈","🚂","🚆","🚇","🚊","🚉","✈️","🛫","🛬","🛩️","💺","🛰️","🚀","🛸","🚁","🛶",
                "⛵","🚤","🛥️","🛳️","⛴️","🚢","🏠","🏡","🏢","🏣","🏥","🏦","🏨","🏩","🏪","🏫"
            ]),
            ClickTypeEmojiCategory(id: "symbols", title: "常用符号与物件", tabIcon: "heart", items: [
                "❤️","🧡","💛","💚","💙","💜","🖤","🤍","🤎","💔","❣️","💕","💞","💓","💗","💖",
                "💘","💝","💟","✨","⭐","🌟","💫","⚡","🔥","💥","💢","💦","💨","🕳️","💣","💬",
                "👁️‍🗨️","🗨️","🗯️","💭","💤","📱","💻","⌨️","🖥️","🖨️","🖱️","📷","📸","📹","🎥","📞",
                "☎️","📟","📠","📺","📻","🎙️","⏰","⌚","🔋","🔌","💡","🔦","🕯️","💰","💴","💵",
                "✅","☑️","✔️","✖️","❌","❎","➕","➖","➗","➰","➿","〽️","✳️","✴️","❇️","‼️",
                "⁉️","❓","❔","❕","❗️","〰️","©️","®️","™️","🔒","🔓","🔑","🛡️","📌","📍","📎"
            ]),
            ClickTypeEmojiCategory(id: "flags", title: "旗帜与徽标", tabIcon: "flag", items: [
                "🏳️","🏴","🏁","🚩","🏳️‍🌈","🇨🇳","🇭🇰","🇲🇴","🇹🇼","🇰🇷","🇯🇵","🇺🇸","🇬🇧","🇫🇷","🇩🇪","🇪🇸",
                "🇮🇹","🇨🇦","🇦🇺","🇳🇿","🇸🇬","🇲🇾","🇹🇭","🇻🇳","🇮🇳","🇧🇷","🇲🇽","🇦🇷","🇨🇭","🇸🇪","🇳🇴","🇳🇱"
            ])
        ]
    }

    private static let pinyinEmojiMap: [String: [String]] = [
        "ye": ["✌️", "😄"],
        "haha": ["😄", "🤣"],
        "xiao": ["😊", "😂"],
        "xiaoku": ["😂", "🤣"],
        "kaixin": ["😄", "🥳"],
        "gaoxing": ["😊", "🎉"],
        "ku": ["😭", "😢"],
        "wuwu": ["😭", "🥺"],
        "weiqu": ["🥺", "🥹"],
        "zan": ["👍", "👏"],
        "bang": ["👍", "🔥"],
        "hao": ["👌", "👍"],
        "ok": ["👌", "✅"],
        "ai": ["❤️", "🥰"],
        "aixin": ["❤️", "💖"],
        "xihuan": ["🥰", "❤️"],
        "memeda": ["😘", "💕"],
        "xiexie": ["🙏", "🌹"],
        "ganxie": ["🙏", "✨"],
        "jiayou": ["💪", "🔥"],
        "huo": ["🔥", "✨"],
        "niu": ["🐮", "👍"],
        "qingzhu": ["🎉", "🥳"],
        "shengri": ["🎂", "🎉"],
        "sikao": ["🤔", "🧐"],
        "wuyu": ["😑", "🙄"],
        "shengqi": ["😡", "😤"],
        "shuijiao": ["😴", "💤"],
        "wanan": ["🌙", "😴"],
        "zaoshang": ["☀️", "☕"],
        "kafei": ["☕", "🧋"],
        "naicha": ["🧋", "🍰"],
        "chifan": ["🍚", "🍜"],
        "feiji": ["✈️", "🧳"],
        "qian": ["💰", "🤑"],
        "shandian": ["⚡", "🚀"]
    ]

    /// 将关联 Emoji 动态穿插至候选流（对应规范第 4 与第 8 槽位，如 `9-3` -> `也 叶 耶 ✌️ 夜 we 爷 😄`）
    public static func injectInlineEmojis(
        into candidates: [ClickTypeCandidate],
        segmentedPinyin: String,
        rawPinyin: String
    ) -> [ClickTypeCandidate] {
        guard !candidates.isEmpty else { return candidates }
        let cleanPy = segmentedPinyin.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: " ", with: "").lowercased()
        let key = cleanPy.isEmpty ? rawPinyin.lowercased() : cleanPy
        guard let emojis = pinyinEmojiMap[key], !emojis.isEmpty else {
            return candidates
        }
        var result = candidates
        let consumed = candidates.first?.consumedKeys ?? rawPinyin.count
        if emojis.count >= 1 {
            let pos1 = min(3, result.count)
            result.insert(
                ClickTypeCandidate(id: -101, word: emojis[0], rawKey: key, consumedKeys: consumed),
                at: pos1
            )
        }
        if emojis.count >= 2 {
            let pos2 = min(7, result.count)
            result.insert(
                ClickTypeCandidate(id: -102, word: emojis[1], rawKey: key, consumedKeys: consumed),
                at: pos2
            )
        }
        return result
    }

    public static func postCommitAssociations(
        for committed: String,
        enginePredictions: [ClickTypeCandidate]
    ) -> (items: [String], semanticAIQuery: String?) {
        let trimmed = committed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil) }

        var list: [String] = []
        if trimmed.contains("输入法") || trimmed.contains("ClickType") || trimmed.contains("素键") {
            list.append(contentsOf: ["(๑•̀ㅂ•́)و✧", "怎么", "真好用", "太好用了", "纯离线"])
        } else if trimmed.contains("谢谢") || trimmed.contains("辛苦") {
            list.append(contentsOf: ["(｡･ω･｡)ﾉ♡", "啦", "你了", "非常感谢", "🙏"])
        } else if trimmed.contains("你好") || trimmed.contains("哈喽") {
            list.append(contentsOf: ["( ´▽｀)", "呀", "请问", "很高兴认识你", "👋"])
        } else {
            list.append("(๑•̀ㅂ•́)و✧")
        }

        for pred in enginePredictions where !pred.word.isEmpty {
            if !list.contains(pred.word) {
                list.append(pred.word)
            }
        }
        let fallbacks = ["的", "了", "吗", "呢", "哈哈", "(≧▽≦)"]
        for fb in fallbacks where list.count < 8 && !list.contains(fb) {
            list.append(fb)
        }

        let aiQuery = shouldTriggerSemanticAI(for: trimmed) ? trimmed : nil
        return (Array(list.prefix(10)), aiQuery)
    }

    public static func shouldTriggerSemanticAI(for text: String) -> Bool {
        let triggers = ["谁", "什么", "怎么", "为什么", "如何", "哪里", "哪儿", "多少", "几", "吗", "？", "?"]
        for t in triggers where text.contains(t) {
            return true
        }
        return text.count >= 4
    }
}

// MARK: - 2. Bidirectional Pure-Offline Live Translator (边写边译)

public enum ClickTypeOfflineTranslator {
    public static let supportedPairs: [(id: String, label: String)] = [
        ("zh-en", "中英互译 ∨"),
        ("en-zh", "英中互译 ∨"),
        ("zh-ja", "中日互译 ∨"),
        ("zh-ko", "中韩互译 ∨")
    ]

    public static func label(for pairID: String) -> String {
        supportedPairs.first(where: { $0.id == pairID })?.label ?? "中英互译 ∨"
    }

    public static func nextPair(after pairID: String) -> String {
        guard let idx = supportedPairs.firstIndex(where: { $0.id == pairID }) else { return "zh-en" }
        return supportedPairs[(idx + 1) % supportedPairs.count].id
    }

    private static let zhToEnSentences: [(String, String)] = [
        ("今天过得怎么样", " How was your day?"),
        ("今天过得还好吗", " How was your day?"),
        ("今天过得", " How was your day"),
        ("今天晚上吃什么", " What's for dinner tonight?"),
        ("晚上吃什么", " What's for dinner?"),
        ("微信输入法", " WeChat Input"),
        ("我是谁", " Who am I"),
        ("你好吗", " How are you?"),
        ("很高兴认识你", " Nice to meet you"),
        ("好久不见", " Long time no see"),
        ("稍等一下", " Just a moment"),
        ("没问题", " No problem"),
        ("不客气", " You're welcome"),
        ("非常感谢", " Thank you very much"),
        ("早上好", " Good morning"),
        ("下午好", " Good afternoon"),
        ("晚上好", " Good evening"),
        ("晚安", " Good night"),
        ("对不起", " I'm sorry"),
        ("不好意思", " Excuse me"),
        ("多少钱", " How much is it?"),
        ("在哪里", " Where is it?"),
        ("怎么走", " How do I get there?"),
        ("太好用了", " Works so well"),
        ("真好用", " Really easy to use")
    ]

    private static let zhToEnLexicon: [(String, String)] = [
        ("今天", "Today"), ("明天", "Tomorrow"), ("昨天", "Yesterday"), ("现在", "Now"),
        ("早上", "morning"), ("中午", "noon"), ("下午", "afternoon"), ("晚上", "evening"),
        ("我们", "we"), ("你们", "you"), ("他们", "they"), ("我", "I"), ("你", "you"), ("他", "he"), ("她", "she"),
        ("喜欢", "like"), ("需要", "need"), ("可以", "can"), ("想要", "want"), ("知道", "know"), ("觉得", "think"),
        ("谢谢", "Thank you"), ("你好", "Hello"), ("再见", "Goodbye"), ("好的", "Okay"), ("收到", "Got it"),
        ("输入法", "input method"), ("键盘", "keyboard"), ("离线", "offline"), ("隐私", "privacy"), ("安全", "secure"),
        ("工作", "work"), ("学习", "study"), ("开会", "in a meeting"), ("吃饭", "eat"), ("休息", "rest"),
        ("天气", "weather"), ("时间", "time"), ("地方", "place"), ("问题", "question"), ("方案", "plan"),
        ("什么", "what"), ("怎么", "how"), ("为什么", "why"), ("哪里", "where"), ("谁", "who"),
        ("很", "very"), ("非常", "really"), ("好", "good"), ("快", "fast"), ("是", "is"), ("在", "at"), ("去", "go to")
    ]

    private static let enToZhLexicon: [String: String] = [
        "hello": "你好", "hi": "嗨", "thanks": "谢谢", "thank": "感谢", "you": "你",
        "today": "今天", "tomorrow": "明天", "yesterday": "昨天", "now": "现在",
        "good": "好", "morning": "早上好", "night": "晚安", "sorry": "抱歉",
        "yes": "是的", "no": "不", "ok": "好的", "okay": "好的", "please": "请",
        "offline": "离线", "privacy": "隐私", "keyboard": "键盘", "voice": "语音",
        "where": "在哪里", "what": "什么", "how": "怎么", "why": "为什么", "who": "谁",
        "love": "喜欢", "like": "喜欢", "need": "需要", "want": "想要", "help": "帮助",
        "work": "工作", "meeting": "会议", "dinner": "晚餐", "lunch": "午餐", "coffee": "咖啡"
    ]

    private static let zhToJaLexicon: [(String, String)] = [
        ("今天过得怎么样", "今日はどうでしたか"), ("今天过得", "今日はどうでしたか"),
        ("今天", "今日"), ("明天", "明日"), ("昨天", "昨日"), ("现在", "今"),
        ("你好", "こんにちは"), ("早上好", "おはようございます"), ("晚上好", "こんばんは"), ("晚安", "おやすみなさい"),
        ("谢谢", "ありがとうございます"), ("对不起", "すみません"), ("没问题", "大丈夫です"), ("好的", "わかりました"),
        ("我是谁", "私は誰ですか"), ("晚上吃什么", "今夜は何を食べますか"), ("微信输入法", "WeChat入力メソッド"),
        ("喜欢", "好き"), ("好吃", "美味しい"), ("多少钱", "いくらですか"), ("在哪里", "どこですか")
    ]

    private static let zhToKoLexicon: [(String, String)] = [
        ("今天过得怎么样", "오늘 하루 어땠어요?"), ("今天过得", "오늘 하루 어땠어요"),
        ("今天", "오늘"), ("明天", "내일"), ("昨天", "어제"), ("现在", "지금"),
        ("你好", "안녕하세요"), ("早上好", "좋은 아침이에요"), ("晚上好", "좋은 저녁이에요"), ("晚安", "잘 자요"),
        ("谢谢", "감사합니다"), ("对不起", "죄송합니다"), ("没问题", "문제없어요"), ("好的", "알겠습니다"),
        ("我是谁", "나는 누구인가"), ("晚上吃什么", "저녁에 뭐 먹을까요?"), ("微信输入法", "위챗 입력기"),
        ("喜欢", "좋아해요"), ("好吃", "맛있어요"), ("多少钱", "얼마예요?"), ("在哪里", "어디예요?")
    ]

    public static func translate(_ rawSource: String, pair: String) -> String {
        let src = rawSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !src.isEmpty else { return "" }

        switch pair {
        case "en-zh":
            let words = src.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if words.isEmpty { return src }
            var out = ""
            for w in words {
                out += enToZhLexicon[w] ?? w
            }
            return out

        case "zh-ja":
            return greedyMap(src, table: zhToJaLexicon, joinWithSpaces: false, leadingSpace: false)

        case "zh-ko":
            return greedyMap(src, table: zhToKoLexicon, joinWithSpaces: true, leadingSpace: true)

        default: // "zh-en"
            for (pat, rep) in zhToEnSentences where src == pat {
                return rep
            }
            var remaining = src
            var tokens: [String] = []
            for (pat, rep) in zhToEnSentences where remaining.hasPrefix(pat) {
                tokens.append(rep.trimmingCharacters(in: .whitespaces))
                remaining.removeFirst(pat.count)
                break
            }
            if !remaining.isEmpty {
                let tail = greedyMap(remaining, table: zhToEnLexicon, joinWithSpaces: true, leadingSpace: false)
                if !tail.isEmpty {
                    tokens.append(tail)
                }
            }
            let joined = tokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard !joined.isEmpty else { return " " + src }
            let cap = joined.prefix(1).uppercased() + joined.dropFirst()
            return " " + cap
        }
    }

    private static func greedyMap(_ text: String, table: [(String, String)], joinWithSpaces: Bool, leadingSpace: Bool) -> String {
        var idx = text.startIndex
        var parts: [String] = []
        while idx < text.endIndex {
            let sub = text[idx...]
            var matched = false
            for (k, v) in table {
                if sub.hasPrefix(k) {
                    parts.append(v)
                    idx = text.index(idx, offsetBy: k.count)
                    matched = true
                    break
                }
            }
            if !matched {
                let ch = String(text[idx])
                if ch == "，" || ch == "," {
                    parts.append(",")
                } else if ch == "。" {
                    parts.append(".")
                } else if ch == "？" || ch == "?" {
                    parts.append("?")
                } else if ch == "！" || ch == "!" {
                    parts.append("!")
                } else {
                    parts.append(ch)
                }
                idx = text.index(after: idx)
            }
        }
        let body = parts.joined(separator: joinWithSpaces ? " " : "")
            .replacingOccurrences(of: " ,", with: ",")
            .replacingOccurrences(of: " .", with: ".")
            .replacingOccurrences(of: " ?", with: "?")
            .replacingOccurrences(of: " !", with: "!")
        return leadingSpace && !body.isEmpty ? (" " + body) : body
    }
}

// MARK: - 3. Pure-Offline Local Smart Assistant (`AI+` & `AI 提问`)

public enum ClickTypeOfflineAssistant {
    public static func responses(for query: String) -> [(badge: String, text: String)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy年M月d日 HH:mm"
        let nowStr = df.string(from: Date())

        if q.contains("我是谁") {
            return [
                ("解答", "我是正在使用 ClickType 纯离线输入法的本机用户，所有击键与词频 100% 留在设备本地。"),
                ("哲思", "「我思故我在」—— 你是掌控自己注意力与数字隐私的独立个体。"),
                ("幽默", "一个拒绝云端窥探、打字飞快的神秘人类 (๑•̀ㅂ•́)و✧")
            ]
        }
        if q.contains("时间") || q.contains("几号") || q.contains("日期") || q.contains("今天") {
            return [
                ("当前时间", nowStr),
                ("礼貌回复", "截至 \(nowStr)，我这边已经确认完毕，随时可以推进。"),
                ("日程跟进", "我们定在今天（\(nowStr.prefix(10))）同步一下最新进展吧。")
            ]
        }
        if q.isEmpty {
            return [
                ("高情商婉拒", "非常感谢邀请，手头正好有个紧急节点要赶，这次先不参加啦，下次一定补上！"),
                ("职场确认", "已收到，我先梳理一下细节，今天下班前给您明确答复。"),
                ("催促进度", "哈喽，想跟进一下咱们上次聊的事项目前进展如何？有需要我配合的随时说～"),
                ("当前时间戳", nowStr)
            ]
        }
        let en = ClickTypeOfflineTranslator.translate(q, pair: "zh-en").trimmingCharacters(in: .whitespaces)
        return [
            ("得体润色", "关于「\(q)」，我已经整理好核心要点，方便的时候我们快速对齐一下。"),
            ("委婉表达", "想请教一下「\(q)」这边目前的安排是怎样的呢？辛苦啦～"),
            ("英文表达", en.isEmpty ? q : en)
        ]
    }
}

// MARK: - 4. Offline Stroke (`笔画`), Wubi 86 (`五笔`), Japanese, Korean & European Decoders

public enum ClickTypeStrokeDecoder {
    // 1:一(横) 2:丨(竖) 3:丿(撇) 4:丶(点/捺) 5:ㄥ(折)
    private static let table: [(code: String, chars: [String])] = [
        ("1", ["一","十","丁","七","下","三","干","于","工","土","士","大","万","与","才","寸","上"]),
        ("11", ["二","三","干","于","工","土","士","王","开","天","夫","专","云","元","无","五","木"]),
        ("12", ["十","丁","下","干","工","土","士","才","寸","大","木","本","来","车","东","西","南"]),
        ("121", ["工","土","士","王","正","五","亚","耳","取","耶","直","真","青","表","麦","走","起"]),
        ("13", ["大","天","夫","太","犬","尤","历","厂","厅","压","厌","厚","原","石","右","左","在"]),
        ("134", ["大","太","天","夫","木","本","术","未","末","来","米","类","夹","爽","奉","奏","春"]),
        ("15", ["七","万","与","牙","车","东","买","卖","麦","专","转","传","轮","软","轻","较","辅"]),
        ("2", ["丨","口","日","中","山","止","上","卡","占","卢","贞","卤","桌","肯","步","旧","早"]),
        ("21", ["上","止","占","卡","卢","卤","贞","桌","肯","步","频","叔","督","餐","齿","龄"]),
        ("25", ["口","日","曰","中","山","田","由","甲","申","四","回","国","因","园","困","图","固"]),
        ("251", ["口","日","中","田","由","甲","申","四","回","国","因","园","目","且","具","县","里"]),
        ("2512", ["中","申","甲","由","田","男","界","思","胃","果","颗","里","量","重","黑","墨"]),
        ("3", ["丿","人","八","入","几","儿","九","乃","刀","力","又","千","川","久","么","乏","币"]),
        ("31", ["千","壬","升","午","年","生","牛","告","失","矢","知","短","气","氢","氧","氮","氯"]),
        ("312", ["千","升","午","牛","生","告","先","赞","选","造","适","活","舌","乱","辞","敌"]),
        ("32", ["什","仁","仅","仆","仇","今","介","仍","从","仑","仓","仔","仕","他","仗","付","仙","代","们","件","任","份","仿","企","伊","伍","伏","伐","休","众","优","伙","会","伟","传","伤","伦","伪","伯","估","伴","伸","似","伽","但","位","低","住","佐","佑","体","何","余","佛","作","你","佩","佳","使","例","供","依","侠","侣","侦","侧","侨","侪","侬","侮","侯","侵","便","促","俄","俊","俗","保","信","俩","俭","修","俯","俱","俸","俺","倍","倒","倔","倘","候","倚","借","倡","倦","倩","倪","伦","值","倾","假","偈","伟","偏","做","停","健","偶","偷","偿","傀","傅","傍","储","催","傲","傻","像","僚","僧","儒"]),
        ("33", ["行","律","很","得","微","德","彻","征","往","待","径","徒","徐","御","循","街","衡"]),
        ("34", ["人","八","入","今","介","从","众","分","公","全","会","合","企","命","金","食","拿"]),
        ("35", ["几","儿","九","乃","风","凤","凰","凡","丹","月","用","甩","周","同","网","冈","刚"]),
        ("4", ["丶","氵","讠","忄","宀","广","疒","门","火","心","必","永","主","立","市","头","半"]),
        ("41", ["主","立","市","玄","衣","京","高","亮","亲","音","章","意","竟","童","站","端","言"]),
        ("44", ["氵","江","河","湖","海","汉","没","法","活","洗","流","深","清","温","满","演","心","快","慢","忙","怀","怕","怪","情","惜","惊","懂","懒"]),
        ("441", ["江","河","汗","污","汤","汪","汽","沃","沈","沉","沙","沟","没","沫","浅","法","泄","沽","泪","油","治","沿","泉","泊","泌","泡","泥","注","泰","泳","泽","洁","洋","洒","洗","洛","洞","津","洪","洲","活","洽","派","流","浅","测","济","浏","浑","浓","浙","浚","浦","浩","浪","浮","浴","海","浸","涂","消","涉","涌","涎","涓","涔","涕","涛","涝","涞","涟","涠","涡","涣","涤","润","涧","涨","涩","涪","涮","涯","液","涵","涸","淀","淄","淅","淆","淇","淋","淌","淑","淖","淘","淙","泪","淞","淡","淤","淦","淫","淬","淮","深","淳","混","淹","添","淼","清","渊","渌","渍","渎","渐","渑","渔","渗","渚","渝","渠","渡","渣","渤","渥","温","渫","渭","港","渲","渴","游","渺","湃","湄","湍","湎","湓","湔","湖","湘","湛","湜","湟","湣","湾","湿","溃","溅","溆","溇","溉","溏","源","溘","溜","溟","溢","溥","微","溪","溯","溱","溲","溴","溶","溷","溺","溻","溽","滁","滂","滃","沧","灭","滇","滋","荥","滑","滓","滔","滕","溏","滚","滞","滟","滠","满","滢","滤","滥","滦","滨","滩","滴","滹","漂","漆","漉","漏","漓","演","漕","漠","漤","漩","漪","漫","漭","漯","漱","漳","漶","渐","漾","浆","潆","潇","潋","潍","潘","潜","潞","潟","潢","潦","潭","潮","潲","潴","潸","潺","潼","澄","澈","澉","澌","澍","澎","澛","澜","澡","澥","澧","澳","澶","澹","激","濂","濉","濑","濒","濞","濠","濡","濩","濯","瀑","瀚","瀛","瀣","瀵","瀹","灌","灏","灞"]),
        ("45", ["讠","计","订","认","讥","讦","讧","讨","让","讪","讫","训","议","讯","记","讲","讳","讴","讵","讶","讷","许","讹","论","讼","讽","设","访","诀","证","诂","诃","评","诅","识","诈","诉","诊","诋","诌","词","诎","诏","译","诒","诓","诔","试","诖","诗","诘","诙","诚","诛","诜","话","诞","诟","诠","诡","询","诣","诤","该","详","诧","诨","诩","诫","诬","语","诮","误","诰","诱","诲","诳","说","诵","诶","请","诸","诹","诺","读","诼","诽","课","诿","谀","谁","谂","调","谄","谅","谆","谇","谈","谊","谋","谌","谍","谎","谏","谐","谑","谒","谓","谔","谕","谖","谗","谘","谙","谚","谛","谜","谝","谟","谠","谡","谢","谣","谤","谥","谦","谧","谨","谩","谪","谫","谬","谭","谮","谯","谰","谱","谲","谳","谴","谵","谶"]),
        ("5", ["ㄥ","乙","了","子","女","飞","习","叉","又","马","乡","买","书","皮","发","边","建"]),
        ("52", ["了","子","孔","孕","存","孙","孝","孟","季","孤","学","孩","孽","队","阳","阴","防","际","陆","陈","降","限","院","除","险","陪","陵","陶","陷","隆","随","隐","隔","障"]),
        ("53", ["女","奴","奶","奸","她","好","如","妃","妄","妆","妇","妈","妊","妍","妒","妓","妖","妗","妙","妥","妨","妩","妪","妫","妮","妯","妲","妹","妻","妾","姆","姊","始","姐","姑","姒","姓","委","姗","姘","姚","姜","姝","姣","姥","姨","姬","姹","姻","姿","威","娃","娄","娅","娆","娇","娈","娉","娌","娑","娓","娘","娜","娟","娠","娣","娥","娩","娱","娲","娴","娶","娼","婀","婆","婉","婊","婕","婚","婢","婧","婪","婴","婵","婶","婷","婺","婿","媒","媚","媛","媪","媲","媳","媵","媸","媾","嫁","嫂","嫉","嫌","嫒","嫔","嫖","嫘","嫚","嫜","嫠","嫡","嫣","嫦","嫩","嫫","嫱","嬉","嬖","嬗","嬛","嬴","嬷","孀"])
    ]

    public static func decode(_ code: String) -> [ClickTypeCandidate] {
        guard !code.isEmpty else { return [] }
        var seen = Set<String>()
        var out: [ClickTypeCandidate] = []

        func matches(_ pattern: String, _ target: String) -> Bool {
            guard target.count >= pattern.count else { return false }
            for (p, t) in zip(pattern, target) {
                if p != "*" && p != t { return false }
            }
            return true
        }

        // Exact length matches first, then prefix matches
        for exactPass in [true, false] {
            for entry in table {
                let ok = exactPass
                    ? (entry.code.count == code.count && matches(code, entry.code))
                    : (entry.code.count > code.count && matches(code, entry.code))
                if ok {
                    for ch in entry.chars where seen.insert(ch).inserted {
                        out.append(ClickTypeCandidate(id: out.count, word: ch, rawKey: code, consumedKeys: code.count))
                        if out.count >= 48 { return out }
                    }
                }
            }
        }
        if out.isEmpty {
            for ch in ["一","二","三","十","口","日","人","大","中","国","的","了","是","不","在","有"] {
                out.append(ClickTypeCandidate(id: out.count, word: ch, rawKey: code, consumedKeys: code.count))
            }
        }
        return out
    }
}

public enum ClickTypeWubiDecoder {
    private static let table: [String: [String]] = [
        "a": ["工","式","东","七"], "aa": ["式","工"], "ad": ["基","期","斯"], "af": ["革","鞋"], "ag": ["七","二十"],
        "ah": ["牙","邪","雅"], "aj": ["划"], "ak": ["或","惑"], "al": ["黄"], "am": ["贡","项","功","攻"],
        "an": ["世","艺","切"], "ap": ["芝"], "aq": ["区","医","匹","巨"], "ar": ["匠","斤"], "as": ["某","谋"],
        "at": ["敌"], "au": ["差"], "aw": ["共","菜","花"], "ax": ["药"], "ay": ["芳"],
        "b": ["了","子","也","耳"], "ba": ["联","聪"], "bb": ["子","孑"], "bc": ["取","聚"], "bd": ["承"],
        "bf": ["陆","际","院"], "bg": ["卫","阻","阳"], "bh": ["耻","职"], "bi": ["孙","阴"], "bj": ["阳","阵"],
        "bk": ["阿","啊"], "bl": ["阵"], "bm": ["随"], "bn": ["也","弛"], "bp": ["院","陀"],
        "bq": ["聊","迎"], "br": ["陪"], "bs": ["极"], "bt": ["降","务"], "bu": ["障"], "bv": ["限","娘"],
        "bw": ["队","阶","除","险"], "bx": ["隐"], "by": ["防","附"],
        "c": ["又","以","经","双"], "ca": ["戏","劝"], "cb": ["邓","艰"], "cc": ["双","叒"], "cd": ["发"],
        "ce": ["鸡","欢"], "cf": ["圣","对"], "cg": ["马","驻"], "ci": ["叉","树"], "ck": ["台","怠"],
        "cl": ["驷"], "cm": ["观"], "cn": ["巴","书"], "co": ["燮"], "cq": ["难"], "cu": ["障"], "cv": ["艰"], "cw": ["登"], "cy": ["驻","骗"],
        "d": ["在","大","地","古"], "da": ["左","友"], "db": ["顾"], "dc": ["友","尤"], "dd": ["大","太","夫"],
        "de": ["有","朋友"], "df": ["压","硅","砖"], "dg": ["石","研","破"], "dh": ["右","布"], "di": ["不","还","砂"],
        "dj": ["厚","百"], "dk": ["右","石"], "dl": ["面","奋"], "dm": ["页","顶","硕"], "dn": ["成","威","感"],
        "dp": ["牵"], "dq": ["克","龙"], "dr": ["原","愿"], "ds": ["套"], "dt": ["故","砍"], "du": ["磁"], "dv": ["套","威"], "dw": ["春","奉"],
        "e": ["有","月","服","朋"], "ea": ["肛"], "eb": ["服","报"], "ec": ["肢"], "ed": ["肤"],
        "ee": ["朋","朋友"], "ef": ["肚","脚"], "eg": ["且","助","胆"], "eh": ["用","脑"], "ei": ["膛"],
        "ej": ["明","肠"], "ek": ["周","胖"], "el": ["胃"], "em": ["同","骨"], "en": ["肥","肌"],
        "ep": ["腔","腕"], "eq": ["胸","胜"], "er": ["肌","股"], "es": ["采"], "et": ["爱","妥"], "eu": ["胜"], "ev": ["妥"], "ew": ["脸"],
        "f": ["地","土","干","十"], "fa": ["卉"], "fb": ["却","支"], "fc": ["支","技"], "fd": ["场"],
        "fe": ["坡"], "ff": ["圭","封"], "fg": ["干","平","士"], "fh": ["直","真","走"], "fi": ["未","示"],
        "fj": ["坦","埋"], "fk": ["吉","喜","嘉"], "fl": ["坤"], "fm": ["坝"], "fn": ["志","块"],
        "fp": ["壹","壶"], "fq": ["境","元","无"], "fr": ["垢"], "fs": ["木"], "ft": ["城","教","孝"], "fu": ["增","境"], "fv": ["专","转"], "fw": ["坐"],
        "g": ["一","王","五","来"], "ga": ["开","刑"], "gb": ["耻"], "gc": ["到"], "gd": ["天","夫"],
        "ge": ["表","青"], "gf": ["理","班"], "gg": ["五","王"], "gh": ["下","正","政"], "gi": ["不","小","求"],
        "gj": ["理","更"], "gk": ["事","豆","吏"], "gl": ["画"], "gm": ["现","规","责"], "gn": ["与","瓦"],
        "go": ["平","来"], "gp": ["定"], "gq": ["元","玩"], "gr": ["碧"], "gs": ["末","未"], "gt": ["麦","责"], "gu": ["平"], "gv": ["妻"], "gw": ["珍"],
        "h": ["上","目","止","此"], "ha": ["虐"], "hb": ["频"], "hc": ["皮"], "hd": ["肯"],
        "he": ["肯","肤"], "hf": ["尘","睦"], "hg": ["睡"], "hh": ["目","盯","步"], "hi": ["步","涉"],
        "hj": ["旧","早"], "hk": ["占","战","点"], "hl": ["瞄"], "hm": ["贞","帧"], "hn": ["卡"],
        "hp": ["瞎"], "hq": ["虎","虑"], "hr": ["督"], "hs": ["相","想"], "ht": ["睡"], "hu": ["瞳"], "hv": ["眼"], "hw": ["睁"],
        "i": ["不","水","小","少"], "ia": ["江","汇","鸿"], "ib": ["涵"], "ic": ["汉","滩"], "id": ["没","泪","浪"],
        "ie": ["消","清","温"], "if": ["法","洁","洼"], "ig": ["汪","注","浅"], "ih": ["涉","止"], "ii": ["水","淼","流"],
        "ij": ["温","湿","渴"], "ik": ["治","沿","浩"], "il": ["油","涸"], "im": ["测","溃"], "in": ["忙","添"],
        "ip": ["深","演","浓"], "iq": ["洗","淘","流"], "ir": ["派","激","白"], "is": ["湘","淋"], "it": ["活","洛","海"], "iu": ["溢","清"], "iv": ["酒","汝"], "iw": ["浴","洽"],
        "j": ["是","日","早","明"], "ja": ["既"], "jb": ["昂"], "jc": ["坚"], "jd": ["昧"],
        "je": ["明","盟"], "jf": ["时","晓","野"], "jg": ["量","星","旦"], "jh": ["早"], "ji": ["晃","暴"],
        "jj": ["昌"], "jk": ["师","临"], "jl": ["果"], "jm": ["遇"], "jn": ["电","晚"], "jp": ["宴"], "jq": ["晚","晃"], "jr": ["景","影"], "js": ["晒"], "jt": ["略","昨"],
        "k": ["中","口","只","号"], "ka": ["呀"], "kb": ["啊","听"], "kc": ["叹"], "kd": ["哭"],
        "ke": ["嘴"], "kf": ["吐","叶"], "kg": ["呈","哩"], "kh": ["中","忠"], "ki": ["吵"],
        "kj": ["唱"], "kk": ["吕","骂","品"], "kl": ["喂"], "km": ["员","呗"], "kn": ["叫","吃"],
        "kp": ["喧"], "kq": ["兄","况"], "kr": ["听"], "ks": ["呆","味"], "kt": ["吃","各","足"], "ku": ["啦"], "kv": ["好"], "kw": ["哈","啥"],
        "l": ["国","田","四","车"], "la": ["东"], "lb": ["邮"], "lc": ["轻"], "ld": ["因","恩"],
        "le": ["胃"], "lf": ["里","墨","畦"], "lg": ["国","团"], "lh": ["甲","申"], "li": ["黑"],
        "lj": ["暗"], "lk": ["回","固"], "ll": ["田","昌"], "lm": ["图"], "ln": ["思","男"], "lp": ["农"], "lq": ["园","圈"], "lr": ["软"], "ls": ["困"], "lt": ["略","备"],
        "m": ["同","山","由","贝"], "ma": ["册"], "mb": ["邮"], "mc": ["峻"], "md": ["央","败"],
        "me": ["骨","崩"], "mf": ["财","崖"], "mg": ["岂","赠"], "mh": ["由","迪"], "mi": ["峭"],
        "mj": ["曲"], "mk": ["贴"], "ml": ["岬"], "mm": ["出"], "mn": ["凯","肉"], "mp": ["贮"], "mq": ["见","观"], "mr": ["贩"], "ms": ["朵"], "mt": ["败","账"],
        "n": ["民","已","书","买"], "na": ["买","卖"], "nb": ["那"], "nc": ["发"], "nd": ["居","刷"],
        "ne": ["屋"], "nf": ["壁","层"], "ng": ["丑","层"], "nh": ["眉"], "ni": ["小","尿"],
        "nj": ["慢"], "nk": ["局","君"], "nl": ["届"], "nm": ["收"], "nn": ["已","己","巳"], "np": ["懂"], "nq": ["怀","快"], "nr": ["怕"], "ns": ["怪"], "nt": ["快","必","忙"],
        "o": ["为","火","米","业"], "oa": ["炼"], "ob": ["迷"], "oc": ["灿"], "od": ["烦","类"],
        "oe": ["粗"], "of": ["烤","灶"], "og": ["业","显"], "oh": ["灯"], "oi": ["少","炒"],
        "oj": ["燥"], "ok": ["粘"], "ol": ["糟"], "om": ["烟"], "on": ["断"], "oo": ["炎"], "op": ["劳","营"], "oq": ["烧","烛"], "or": ["灯"], "os": ["煤"], "ot": ["数","粉"],
        "p": ["这","之","主","定"], "pa": ["宽"], "pb": ["迎"], "pc": ["边"], "pd": ["突","宏"],
        "pe": ["宜"], "pf": ["完","宝","室"], "pg": ["定","宣"], "ph": ["定"], "pi": ["察"],
        "pj": ["宿"], "pk": ["官","宫","害"], "pl": ["审","富"], "pm": ["宙"], "pn": ["密"], "pp": ["冠"], "pq": ["完","院"], "pr": ["客","额"], "ps": ["案","宋"], "pt": ["客","家"],
        "q": ["我","金","儿","色"], "qa": ["钱"], "qb": ["迎"], "qc": ["钦"], "qd": ["然","狗"],
        "qe": ["月","然"], "qf": ["外","钱"], "qg": ["键","生"], "qh": ["留"], "qi": ["锁"],
        "qj": ["锡","旬"], "qk": ["名","各"], "ql": ["甸"], "qm": ["负","镜"], "qn": ["色","免","多"],
        "qp": ["铁"], "qq": ["多","爻"], "qr": ["白","的"], "qs": ["乐"], "qt": ["我","杀"], "qu": ["镜"], "qv": ["狠"], "qw": ["欠","尔"],
        "r": ["的","手","白","看"], "ra": ["找","拉"], "rb": ["报","揖"], "rc": ["投","拨"], "rd": ["拔","捧"],
        "re": ["拥","采"], "rf": ["打","持","挂","技"], "rg": ["提","握","排"], "rh": ["看","掉"], "ri": ["抄","挡"],
        "rj": ["捏","担"], "rk": ["扣","损"], "rl": ["押","抽"], "rm": ["损"], "rn": ["把","撰"],
        "rp": ["接","控","按"], "rq": ["换","挑"], "rr": ["手","拜"], "rs": ["探"], "rt": ["的","失","括"], "ru": ["拉","接"], "rv": ["接","扫"], "rw": ["拾","推"],
        "s": ["要","木","西","机"], "sa": ["栈"], "sb": ["椰"], "sc": ["权"], "sd": ["模"],
        "se": ["棚"], "sf": ["村","杜"], "sg": ["本","柱"], "sh": ["相","想"], "si": ["标","禁"],
        "sj": ["查","果"], "sk": ["可","哥","束"], "sl": ["西"], "sm": ["机","枫"], "sn": ["札"],
        "sp": ["核"], "sq": ["概"], "sr": ["析","板"], "ss": ["林","森"], "st": ["格","枚"], "su": ["校","样"], "sv": ["要","樱"], "sw": ["检"],
        "t": ["和","禾","生","年"], "ta": ["算"], "tb": ["稳"], "tc": ["私"], "td": ["知","秋"],
        "te": ["程","稻"], "tf": ["先","告","生","特"], "tg": ["生","重"], "th": ["自","息"], "ti": ["秒"],
        "tj": ["香","得"], "tk": ["和","程","知"], "tl": ["备","徊"], "tm": ["身"], "tn": ["气","每"],
        "tp": ["管","篇"], "tq": ["选","我"], "tr": ["行","待"], "ts": ["箱"], "tt": ["竹","笑"], "tu": ["税"], "tv": ["委","魏"], "tw": ["答","签"],
        "u": ["产","立","六","前"], "ua": ["羞"], "ub": ["部"], "uc": ["准"], "ud": ["美","壮"],
        "ue": ["前","煎"], "uf": ["音","章","站"], "ug": ["主","兰","差"], "uh": ["站","产"], "ui": ["州"],
        "uj": ["音","意","竟"], "uk": ["善","商"], "ul": ["曾"], "um": ["资","次"], "un": ["意","慈"],
        "up": ["字","学"], "uq": ["兑","说"], "ur": ["新","亲"], "us": ["亲"], "ut": ["产","冷"], "uu": ["并"], "uv": ["装","姿"], "uw": ["冷","决"],
        "v": ["发","女","好","如"], "va": ["寻"], "vb": ["好","妇"], "vc": ["欢","艰"], "vd": ["姨"],
        "ve": ["奶"], "vf": ["娃","妹"], "vg": ["姐","姓"], "vh": ["录"], "vi": ["录"],
        "vj": ["婚"], "vk": ["如","加"], "vl": ["姻"], "vm": ["灵"], "vn": ["己","改"],
        "vp": ["嫁","婶"], "vq": ["她","妈"], "vr": ["娘"], "vs": ["群"], "vt": ["务"], "vu": ["嫌"], "vv": ["奸"], "vw": ["娱"],
        "w": ["人","们","他","你"], "wa": ["代","化"], "wb": ["他","们"], "wc": ["仅"], "wd": ["体","休"],
        "we": ["月","作"], "wf": ["什","佳","仕"], "wg": ["全","任","住"], "wh": ["仁","作"], "wi": ["你","小"],
        "wj": ["但","得"], "wk": ["保","信","何"], "wl": ["佃"], "wm": ["们","侦"], "wn": ["他","仙"],
        "wp": ["停","字"], "wq": ["你","您"], "wr": ["白","伯"], "ws": ["休","体"], "wt": ["八","做","分"], "wu": ["位","倍"], "wv": ["使"], "ww": ["从","众"],
        "x": ["经","幺","线","给"], "xa": ["红","功"], "xb": ["纪"], "xc": ["经","级"], "xd": ["纵","缄"],
        "xe": ["缓"], "xf": ["结","绩","续"], "xg": ["线","组"], "xh": ["绰"], "xi": ["统","纱"],
        "xj": ["细"], "xk": ["织"], "xl": ["细"], "xm": ["纲"], "xn": ["纪","约"],
        "xp": ["综","缩"], "xq": ["绝","统"], "xr": ["约","缴"], "xs": ["维"], "xt": ["终","络"], "xu": ["缔"], "xv": ["绿"], "xw": ["给","绘"],
        "y": ["主","言","文","方"], "ya": ["试","识"], "yb": ["记"], "yc": ["设"], "yd": ["诚"],
        "ye": ["请","谓"], "yf": ["诗","语","读"], "yg": ["证","评","主"], "yh": ["让","计"], "yi": ["就","京"],
        "yj": ["训"], "yk": ["识","话","语"], "yl": ["课"], "ym": ["调"], "yn": ["房","记","认"],
        "yp": ["写","谊"], "yq": ["说","高"], "yr": ["诉","新"], "ys": ["席"], "yt": ["放","文","务"], "yu": ["市","站","刻"], "yv": ["安"], "yw": ["衣","诊"],
        "wqvb": ["你好"], "wqv": ["你好"], "ygfc": ["输入法"], "lglg": ["中国"], "jff": ["时间"], "ipb": ["深"]
    ]

    public static func decode(_ raw: String, fallbackCandidates: [ClickTypeCandidate]) -> [ClickTypeCandidate] {
        let code = raw.lowercased()
        guard !code.isEmpty else { return [] }
        var out: [ClickTypeCandidate] = []
        var seen = Set<String>()

        if let exact = table[code] {
            for w in exact where seen.insert(w).inserted {
                out.append(ClickTypeCandidate(id: out.count, word: w, rawKey: code, consumedKeys: code.count))
            }
        }
        for key in table.keys.sorted() where key.hasPrefix(code) && key != code {
            if let arr = table[key] {
                for w in arr where seen.insert(w).inserted {
                    out.append(ClickTypeCandidate(id: out.count, word: w, rawKey: code, consumedKeys: code.count))
                    if out.count >= 16 { break }
                }
            }
            if out.count >= 16 { break }
        }
        // 五笔拼音混输无缝补充
        for fb in fallbackCandidates where !fb.isPrediction && seen.insert(fb.word).inserted {
            out.append(ClickTypeCandidate(id: out.count, word: fb.word, rawKey: code, consumedKeys: code.count))
            if out.count >= 24 { break }
        }
        return out
    }
}

// MARK: - 5. Pure-Offline Geometric Multi-Stroke Handwriting Recognizer (`手写键盘` / `手写找字`)

public enum ClickTypeHandwritingRecognizer {
    // Stroke primitive codes: H(横), V(竖), S(撇), B(捺/点), Z(折/钩)
    private struct Signature {
        let char: String
        let pinyin: String
        let pattern: String
    }

    private static let signatures: [Signature] = [
        Signature(char: "一", pinyin: "yī", pattern: "H"),
        Signature(char: "丨", pinyin: "gǔn", pattern: "V"),
        Signature(char: "丿", pinyin: "piě", pattern: "S"),
        Signature(char: "乙", pinyin: "yǐ", pattern: "Z"),
        Signature(char: "二", pinyin: "èr", pattern: "HH"),
        Signature(char: "十", pinyin: "shí", pattern: "HV"),
        Signature(char: "丁", pinyin: "dīng", pattern: "HV"),
        Signature(char: "厂", pinyin: "chǎng", pattern: "HS"),
        Signature(char: "七", pinyin: "qī", pattern: "HZ"),
        Signature(char: "人", pinyin: "rén", pattern: "SB"),
        Signature(char: "入", pinyin: "rù", pattern: "SB"),
        Signature(char: "八", pinyin: "bā", pattern: "SB"),
        Signature(char: "几", pinyin: "jǐ", pattern: "SZ"),
        Signature(char: "儿", pinyin: "ér", pattern: "SZ"),
        Signature(char: "了", pinyin: "le", pattern: "ZV"),
        Signature(char: "力", pinyin: "lì", pattern: "ZS"),
        Signature(char: "刀", pinyin: "dāo", pattern: "ZS"),
        Signature(char: "又", pinyin: "yòu", pattern: "ZB"),
        Signature(char: "九", pinyin: "jiǔ", pattern: "SZ"),
        Signature(char: "三", pinyin: "sān", pattern: "HHH"),
        Signature(char: "干", pinyin: "gān", pattern: "HHV"),
        Signature(char: "于", pinyin: "yú", pattern: "HHV"),
        Signature(char: "工", pinyin: "gōng", pattern: "HVH"),
        Signature(char: "土", pinyin: "tǔ", pattern: "HVH"),
        Signature(char: "士", pinyin: "shì", pattern: "HVH"),
        Signature(char: "下", pinyin: "xià", pattern: "HVB"),
        Signature(char: "上", pinyin: "shàng", pattern: "VHH"),
        Signature(char: "大", pinyin: "dà", pattern: "HSB"),
        Signature(char: "丈", pinyin: "zhàng", pattern: "HSB"),
        Signature(char: "万", pinyin: "wàn", pattern: "HZS"),
        Signature(char: "寸", pinyin: "cùn", pattern: "HVB"),
        Signature(char: "小", pinyin: "xiǎo", pattern: "VSB"),
        Signature(char: "口", pinyin: "kǒu", pattern: "VZH"),
        Signature(char: "山", pinyin: "shān", pattern: "VZV"),
        Signature(char: "千", pinyin: "qiān", pattern: "SHV"),
        Signature(char: "川", pinyin: "chuān", pattern: "SVV"),
        Signature(char: "个", pinyin: "gè", pattern: "SBV"),
        Signature(char: "子", pinyin: "zǐ", pattern: "ZVH"),
        Signature(char: "女", pinyin: "nǚ", pattern: "ZSH"),
        Signature(char: "飞", pinyin: "fēi", pattern: "ZSB"),
        Signature(char: "马", pinyin: "mǎ", pattern: "ZZH"),
        Signature(char: "门", pinyin: "mén", pattern: "BVZ"),
        Signature(char: "王", pinyin: "wáng", pattern: "HHVH"),
        Signature(char: "天", pinyin: "tiān", pattern: "HHSB"),
        Signature(char: "夫", pinyin: "fū", pattern: "HHSB"),
        Signature(char: "元", pinyin: "yuán", pattern: "HHSZ"),
        Signature(char: "无", pinyin: "wú", pattern: "HHSZ"),
        Signature(char: "云", pinyin: "yún", pattern: "HHZB"),
        Signature(char: "木", pinyin: "mù", pattern: "HVSB"),
        Signature(char: "五", pinyin: "wǔ", pattern: "HVZH"),
        Signature(char: "不", pinyin: "bù", pattern: "HSVB"),
        Signature(char: "太", pinyin: "tài", pattern: "HSBB"),
        Signature(char: "车", pinyin: "chē", pattern: "HZHV"),
        Signature(char: "中", pinyin: "zhōng", pattern: "VZHV"),
        Signature(char: "日", pinyin: "rì", pattern: "VZHH"),
        Signature(char: "内", pinyin: "nèi", pattern: "VZSB"),
        Signature(char: "水", pinyin: "shuǐ", pattern: "VZSB"),
        Signature(char: "见", pinyin: "jiàn", pattern: "VZSZ"),
        Signature(char: "牛", pinyin: "niú", pattern: "SHHV"),
        Signature(char: "手", pinyin: "shǒu", pattern: "SHHV"),
        Signature(char: "毛", pinyin: "máo", pattern: "SHHZ"),
        Signature(char: "气", pinyin: "qì", pattern: "SHHZ"),
        Signature(char: "长", pinyin: "cháng", pattern: "SHZB"),
        Signature(char: "今", pinyin: "jīn", pattern: "SBHZ"),
        Signature(char: "公", pinyin: "gōng", pattern: "SBZB"),
        Signature(char: "分", pinyin: "fēn", pattern: "SBZS"),
        Signature(char: "月", pinyin: "yuè", pattern: "SZHH"),
        Signature(char: "风", pinyin: "fēng", pattern: "SZSB"),
        Signature(char: "心", pinyin: "xīn", pattern: "BZBB"),
        Signature(char: "火", pinyin: "huǒ", pattern: "BSBS"),
        Signature(char: "文", pinyin: "wén", pattern: "BHSB"),
        Signature(char: "方", pinyin: "fāng", pattern: "BHZS"),
        Signature(char: "为", pinyin: "wèi", pattern: "BSZB"),
        Signature(char: "书", pinyin: "shū", pattern: "ZZVB"),
        Signature(char: "玉", pinyin: "yù", pattern: "HHVHB"),
        Signature(char: "正", pinyin: "zhèng", pattern: "HVHVH"),
        Signature(char: "去", pinyin: "qù", pattern: "HVHZB"),
        Signature(char: "本", pinyin: "běn", pattern: "HVSBH"),
        Signature(char: "可", pinyin: "kě", pattern: "HVZHV"),
        Signature(char: "左", pinyin: "zuǒ", pattern: "HSHVH"),
        Signature(char: "右", pinyin: "yòu", pattern: "HSVZH"),
        Signature(char: "石", pinyin: "shí", pattern: "HSVZH"),
        Signature(char: "东", pinyin: "dōng", pattern: "HZVSB"),
        Signature(char: "田", pinyin: "tián", pattern: "VZHvh".uppercased()),
        Signature(char: "由", pinyin: "yóu", pattern: "VZHvh".uppercased()),
        Signature(char: "甲", pinyin: "jiǎ", pattern: "VZHHV"),
        Signature(char: "申", pinyin: "shēn", pattern: "VZHHV"),
        Signature(char: "四", pinyin: "sì", pattern: "VZSZH"),
        Signature(char: "目", pinyin: "mù", pattern: "VZHHH"),
        Signature(char: "生", pinyin: "shēng", pattern: "SHHVH"),
        Signature(char: "失", pinyin: "shī", pattern: "SHHSB"),
        Signature(char: "白", pinyin: "bái", pattern: "SVZHH"),
        Signature(char: "他", pinyin: "tā", pattern: "SVZVV"),
        Signature(char: "们", pinyin: "men", pattern: "SVBVZ"),
        Signature(char: "用", pinyin: "yòng", pattern: "SZHHV"),
        Signature(char: "包", pinyin: "bāo", pattern: "SZZHZ"),
        Signature(char: "主", pinyin: "zhǔ", pattern: "BHHVH"),
        Signature(char: "立", pinyin: "lì", pattern: "BHBSH"),
        Signature(char: "半", pinyin: "bàn", pattern: "BSHHV"),
        Signature(char: "头", pinyin: "tóu", pattern: "BBHSB"),
        Signature(char: "写", pinyin: "xiě", pattern: "BZHZH"),
        Signature(char: "发", pinyin: "fā", pattern: "ZHSBB"),
        Signature(char: "对", pinyin: "duì", pattern: "ZBHVB"),
        Signature(char: "出", pinyin: "chū", pattern: "ZVZVV"),
        Signature(char: "在", pinyin: "zài", pattern: "HSVHVH"),
        Signature(char: "有", pinyin: "yǒu", pattern: "HSVZHH"),
        Signature(char: "百", pinyin: "bǎi", pattern: "HSVZHH"),
        Signature(char: "西", pinyin: "xī", pattern: "HVZSZH"),
        Signature(char: "回", pinyin: "huí", pattern: "VZVZHH"),
        Signature(char: "同", pinyin: "tóng", pattern: "VZHVZH"),
        Signature(char: "早", pinyin: "zǎo", pattern: "VZHHHV"),
        Signature(char: "先", pinyin: "xiān", pattern: "SHHVSZ"),
        Signature(char: "年", pinyin: "nián", pattern: "SHHHVH"),
        Signature(char: "自", pinyin: "zì", pattern: "SVZHHH"),
        Signature(char: "休", pinyin: "xiū", pattern: "SVHVSB"),
        Signature(char: "会", pinyin: "huì", pattern: "SBHHZB"),
        Signature(char: "合", pinyin: "hé", pattern: "SBHVZH"),
        Signature(char: "多", pinyin: "duō", pattern: "SZBSZB"),
        Signature(char: "好", pinyin: "hǎo", pattern: "ZSHZVH"),
        Signature(char: "如", pinyin: "rú", pattern: "ZSHVZH"),
        Signature(char: "字", pinyin: "zì", pattern: "BZHZVH"),
        Signature(char: "安", pinyin: "ān", pattern: "BZHZSH"),
        Signature(char: "我", pinyin: "wǒ", pattern: "SHVSHZB"),
        Signature(char: "你", pinyin: "nǐ", pattern: "SVSZVSB"),
        Signature(char: "来", pinyin: "lái", pattern: "HBSHVSB"),
        Signature(char: "时", pinyin: "shí", pattern: "VZHHHVB"),
        Signature(char: "里", pinyin: "lǐ", pattern: "VZHHVHH"),
        Signature(char: "没", pinyin: "méi", pattern: "BBBSZZB"),
        Signature(char: "说", pinyin: "shuō", pattern: "BZBSVZH"),
        Signature(char: "国", pinyin: "guó", pattern: "VZHHVHBH"),
        Signature(char: "明", pinyin: "míng", pattern: "VZHHVZZH"),
        Signature(char: "的", pinyin: "de", pattern: "SVZHHSVB"),
        Signature(char: "和", pinyin: "hé", pattern: "SHVSBVZH"),
        Signature(char: "学", pinyin: "xué", pattern: "BBBSZZVH"),
        Signature(char: "是", pinyin: "shì", pattern: "VZHHHVHSB"),
        Signature(char: "看", pinyin: "kàn", pattern: "SHHSSVZHHH"),
        Signature(char: "谢", pinyin: "xiè", pattern: "BZSVZHHHSHVB"),
        Signature(char: "微", pinyin: "wēi", pattern: "SSVVZVHSHSZSB"),
        Signature(char: "信", pinyin: "xìn", pattern: "SVBHHHVZH"),
        Signature(char: "输", pinyin: "shū", pattern: "HZHVSHVZZHVV"),
        Signature(char: "法", pinyin: "fǎ", pattern: "BBBHVHZB")
    ]

    public static func classifyStroke(_ pts: [CGPoint]) -> Character {
        guard pts.count >= 2 else { return "B" }
        let first = pts.first!
        let last = pts.last!
        let dx = last.x - first.x
        let dy = last.y - first.y
        let chord = hypot(dx, dy)

        var pathLen: CGFloat = 0
        var maxTurnDot: CGFloat = 1.0
        for i in 1..<pts.count {
            pathLen += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        if pts.count >= 5 {
            let mid = pts[pts.count / 2]
            let v1 = CGPoint(x: mid.x - first.x, y: mid.y - first.y)
            let v2 = CGPoint(x: last.x - mid.x, y: last.y - mid.y)
            let l1 = hypot(v1.x, v1.y)
            let l2 = hypot(v2.x, v2.y)
            if l1 > 6 && l2 > 6 {
                maxTurnDot = (v1.x * v2.x + v1.y * v2.y) / (l1 * l2)
            }
        }

        if pathLen < 18 {
            return "B"
        }
        // Sharp corner /折
        if pathLen > chord * 1.32 || maxTurnDot < 0.45 {
            return "Z"
        }
        let angle = atan2(dy, dx) * 180.0 / .pi // -180..180, 0 is right, 90 is down
        if angle >= -28 && angle <= 28 {
            return "H"
        } else if angle > 62 && angle < 116 {
            return "V"
        } else if angle >= 116 || angle < -116 {
            return "S"
        } else if angle > 28 && angle <= 62 {
            return "B"
        } else {
            return "H"
        }
    }

    public static func recognize(strokes: [[CGPoint]], showPinyinAnnotation: Bool) -> [ClickTypeCandidate] {
        guard !strokes.isEmpty else { return [] }
        let pat = String(strokes.map { classifyStroke($0) })
        let n = pat.count

        struct Scored {
            let sig: Signature
            let dist: Double
        }

        var scored: [Scored] = []
        scored.reserveCapacity(signatures.count)
        for sig in signatures {
            let lenDiff = abs(sig.pattern.count - n)
            if lenDiff > 4 { continue }
            var mismatches = Double(lenDiff) * 1.35
            let common = min(sig.pattern.count, n)
            let a = Array(pat)
            let b = Array(sig.pattern)
            for i in 0..<common where a[i] != b[i] {
                // Soft penalty for visually close strokes (e.g. B vs S, Z vs H/V)
                mismatches += 0.95
            }
            if b.first == a.first {
                mismatches -= 0.45
            }
            if sig.pattern.count == n {
                mismatches -= 0.65
            }
            scored.append(Scored(sig: sig, dist: mismatches))
        }

        scored.sort { $0.dist < $1.dist }
        var out: [ClickTypeCandidate] = []
        var seen = Set<String>()
        for item in scored.prefix(24) {
            if seen.insert(item.sig.char).inserted {
                let label = showPinyinAnnotation ? "\(item.sig.char)(\(item.sig.pinyin))" : item.sig.char
                out.append(ClickTypeCandidate(id: out.count, word: label, rawKey: item.sig.char, consumedKeys: n))
            }
        }
        return out
    }
}

// MARK: - 6. Japanese Romaji -> Kana & Korean 2-Set Hangul & European Diacritics

public enum ClickTypeJapaneseDecoder {
    private static let table: [(String, String, String)] = [
        ("ltsu","っ","ッ"), ("xtsu","っ","ッ"), ("kya","きゃ","キャ"), ("kyu","きゅ","キュ"), ("kyo","きょ","キョ"),
        ("sha","しゃ","シャ"), ("shu","しゅ","シュ"), ("sho","しょ","ショ"), ("sya","しゃ","シャ"), ("syu","しゅ","シュ"), ("syo","しょ","ショ"),
        ("cha","ちゃ","チャ"), ("chu","ちゅ","チュ"), ("cho","ちょ","チョ"), ("tya","ちゃ","チャ"), ("tyu","ちゅ","チュ"), ("tyo","ちょ","チョ"),
        ("nya","にゃ","ニャ"), ("nyu","にゅ","ニュ"), ("nyo","にょ","ニョ"), ("hya","ひゃ","ヒャ"), ("hyu","ひゅ","ヒュ"), ("hyo","ひょ","ヒョ"),
        ("mya","みゃ","ミャ"), ("myu","みゅ","ミュ"), ("myo","みょ","ミョ"), ("rya","りゃ","リャ"), ("ryu","りゅ","リュ"), ("ryo","りょ","リョ"),
        ("gya","ぎゃ","ギャ"), ("gyu","ぎゅ","ギュ"), ("gyo","ぎょ","ギョ"), ("bya","びゃ","ビャ"), ("byu","びゅ","ビュ"), ("byo","びょ","ビョ"),
        ("pya","ぴゃ","ピャ"), ("pyu","ぴゅ","ピュ"), ("pyo","ぴょ","ピョ"), ("ja","じゃ","ジャ"), ("ju","じゅ","ジュ"), ("jo","じょ","ジョ"),
        ("shi","し","シ"), ("chi","ち","チ"), ("tsu","つ","ツ"), ("fu","ふ","フ"),
        ("ka","か","カ"), ("ki","き","キ"), ("ku","く","ク"), ("ke","け","ケ"), ("ko","こ","コ"),
        ("sa","さ","サ"), ("si","し","シ"), ("su","す","ス"), ("se","せ","セ"), ("so","そ","ソ"),
        ("ta","た","タ"), ("ti","ち","チ"), ("tu","つ","ツ"), ("te","て","テ"), ("to","と","ト"),
        ("na","な","ナ"), ("ni","に","ニ"), ("nu","ぬ","ヌ"), ("ne","ね","ネ"), ("no","の","ノ"),
        ("ha","は","ハ"), ("hi","ひ","ヒ"), ("hu","ふ","フ"), ("he","へ","ヘ"), ("ho","ほ","ホ"),
        ("ma","ま","マ"), ("mi","み","ミ"), ("mu","む","ム"), ("me","め","メ"), ("mo","も","モ"),
        ("ya","や","ヤ"), ("yu","ゆ","ユ"), ("yo","よ","ヨ"),
        ("ra","ら","ラ"), ("ri","り","リ"), ("ru","る","ル"), ("re","れ","レ"), ("ro","ろ","ロ"),
        ("wa","わ","ワ"), ("wo","を","ヲ"), ("nn","ん","ン"),
        ("ga","が","ガ"), ("gi","ぎ","ギ"), ("gu","ぐ","グ"), ("ge","げ","ゲ"), ("go","ご","ゴ"),
        ("za","ざ","ザ"), ("ji","じ","ジ"), ("zi","じ","ジ"), ("zu","ず","ズ"), ("ze","ぜ","ゼ"), ("zo","ぞ","ゾ"),
        ("da","だ","ダ"), ("di","ぢ","ヂ"), ("du","づ","ヅ"), ("de","で","デ"), ("do","ど","ド"),
        ("ba","ば","バ"), ("bi","び","ビ"), ("bu","ぶ","ブ"), ("be","べ","ベ"), ("bo","ぼ","ボ"),
        ("pa","ぱ","パ"), ("pi","ぴ","ピ"), ("pu","ぷ","プ"), ("pe","ぺ","ペ"), ("po","ぽ","ポ"),
        ("a","あ","ア"), ("i","い","イ"), ("u","う","ウ"), ("e","え","エ"), ("o","お","オ")
    ]

    private static let phrases: [String: [String]] = [
        "konnichiha": ["こんにちは", "今日は"],
        "konnichiwa": ["こんにちは", "今日は"],
        "arigatou": ["ありがとう", "ありがとうございます"],
        "sumimasen": ["すみません", "済みません"],
        "ohayou": ["おはよう", "おはようございます"],
        "konbanha": ["こんばんは", "今晩は"],
        "watashi": ["私", "わたし"],
        "nihongo": ["日本語", "にほんご"],
        "tokyo": ["東京", "とうきょう"],
        "suki": ["好き", "すき"],
        "hai": ["はい", "ハイ"]
    ]

    public static func decode(_ raw: String) -> (hiragana: String, candidates: [ClickTypeCandidate]) {
        let s = raw.lowercased()
        guard !s.isEmpty else { return ("", []) }
        var hira = ""
        var kata = ""
        var chars = Array(s)
        var i = 0
        while i < chars.count {
            // Double consonant -> っ / ッ
            if i + 1 < chars.count && chars[i] == chars[i + 1] && !"aeiouny".contains(chars[i]) {
                hira += "っ"
                kata += "ッ"
                i += 1
                continue
            }
            let rem = String(chars[i...])
            var matched = false
            for (rom, h, k) in table {
                if rem.hasPrefix(rom) {
                    hira += h
                    kata += k
                    i += rom.count
                    matched = true
                    break
                }
            }
            if !matched {
                if chars[i] == "n" && i + 1 < chars.count && !"aeiouy".contains(chars[i + 1]) {
                    hira += "ん"
                    kata += "ン"
                } else {
                    hira.append(chars[i])
                    kata.append(chars[i])
                }
                i += 1
            }
        }
        var out: [ClickTypeCandidate] = []
        if let ph = phrases[s] {
            for p in ph {
                out.append(ClickTypeCandidate(id: out.count, word: p, rawKey: s, consumedKeys: s.count))
            }
        }
        out.append(ClickTypeCandidate(id: out.count, word: hira, rawKey: s, consumedKeys: s.count))
        if kata != hira {
            out.append(ClickTypeCandidate(id: out.count, word: kata, rawKey: s, consumedKeys: s.count))
        }
        out.append(ClickTypeCandidate(id: out.count, word: raw, rawKey: s, consumedKeys: s.count, isEnglish: true))
        return (hira, out)
    }
}

public enum ClickTypeKoreanHangul {
    // 2-Set (두벌식) QWERTY -> Hangul Jamo mapping & Unicode U+AC00 syllable composition
    public static let keyLabelMap: [Character: (normal: String, shifted: String)] = [
        "q": ("ㅂ","ㅃ"), "w": ("ㅈ","ㅉ"), "e": ("ㄷ","ㄸ"), "r": ("ㄱ","ㄲ"), "t": ("ㅅ","ㅆ"),
        "y": ("ㅛ","ㅛ"), "u": ("ㅕ","ㅕ"), "i": ("ㅑ","ㅑ"), "o": ("ㅐ","ㅒ"), "p": ("ㅔ","ㅖ"),
        "a": ("ㅁ","ㅁ"), "s": ("ㄴ","ㄴ"), "d": ("ㅇ","ㅇ"), "f": ("ㄹ","ㄹ"), "g": ("ㅎ","ㅎ"),
        "h": ("ㅗ","ㅗ"), "j": ("ㅓ","ㅓ"), "k": ("ㅏ","ㅏ"), "l": ("ㅣ","ㅣ"),
        "z": ("ㅋ","ㅋ"), "x": ("ㅌ","ㅌ"), "c": ("ㅊ","ㅊ"), "v": ("ㅍ","ㅍ"),
        "b": ("ㅠ","ㅠ"), "n": ("ㅜ","ㅜ"), "m": ("ㅡ","ㅡ")
    ]

    private static let choseong: [String] = ["ㄱ","ㄲ","ㄴ","ㄷ","ㄸ","ㄹ","ㅁ","ㅂ","ㅃ","ㅅ","ㅆ","ㅇ","ㅈ","ㅉ","ㅊ","ㅋ","ㅌ","ㅍ","ㅎ"]
    private static let jungseong: [String] = ["ㅏ","ㅐ","ㅑ","ㅒ","ㅓ","ㅔ","ㅕ","ㅖ","ㅗ","ㅘ","ㅙ","ㅚ","ㅛ","ㅜ","ㅝ","ㅞ","ㅟ","ㅠ","ㅡ","ㅢ","ㅣ"]
    private static let jongseong: [String] = ["","ㄱ","ㄲ","ㄳ","ㄴ","ㄵ","ㄶ","ㄷ","ㄹ","ㄺ","ㄻ","ㄼ","ㄽ","ㄾ","ㄿ","ㅀ","ㅁ","ㅂ","ㅄ","ㅅ","ㅆ","ㅇ","ㅈ","ㅊ","ㅋ","ㅌ","ㅍ","ㅎ"]

    private static let compoundVowels: [String: String] = [
        "ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ",
        "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ",
        "ㅡㅣ": "ㅢ"
    ]
    private static let compoundFinals: [String: String] = [
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ",
        "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㅀ",
        "ㅂㅅ": "ㅄ"
    ]
    private static let splitFinals: [String: (String, String)] = [
        "ㄳ": ("ㄱ","ㅅ"), "ㄵ": ("ㄴ","ㅈ"), "ㄶ": ("ㄴ","ㅎ"),
        "ㄺ": ("ㄹ","ㄱ"), "ㄻ": ("ㄹ","ㅁ"), "ㄼ": ("ㄹ","ㅂ"), "ㄽ": ("ㄹ","ㅅ"), "ㄾ": ("ㄹ","ㅌ"), "ㅀ": ("ㄹ","ㅎ"),
        "ㅄ": ("ㅂ","ㅅ")
    ]

    public static func jamo(for key: Character, shifted: Bool) -> String? {
        guard let low = key.lowercased().first, let pair = keyLabelMap[low] else { return nil }
        return shifted ? pair.shifted : pair.normal
    }

    public static func compose(_ jamoSeq: [String]) -> String {
        var result = ""
        var l: Int? = nil
        var v: Int? = nil
        var t: Int = 0

        func flush() {
            if let li = l, let vi = v {
                let code = 0xAC00 + (li * 21 + vi) * 28 + t
                if let sc = UnicodeScalar(code) { result.append(Character(sc)) }
            } else if let li = l {
                result += choseong[li]
            } else if let vi = v {
                result += jungseong[vi]
            }
            l = nil; v = nil; t = 0
        }

        for j in jamoSeq {
            let isV = jungseong.contains(j)
            if !isV {
                if l == nil {
                    l = choseong.firstIndex(of: j)
                    if l == nil { result += j }
                } else if v == nil {
                    flush()
                    l = choseong.firstIndex(of: j)
                } else if t == 0 {
                    if let ti = jongseong.firstIndex(of: j), ti > 0 {
                        t = ti
                    } else {
                        flush()
                        l = choseong.firstIndex(of: j)
                    }
                } else {
                    let curT = jongseong[t]
                    if let comb = compoundFinals[curT + j], let combIdx = jongseong.firstIndex(of: comb) {
                        t = combIdx
                    } else {
                        flush()
                        l = choseong.firstIndex(of: j)
                    }
                }
            } else {
                let viNew = jungseong.firstIndex(of: j)!
                if l == nil && v == nil {
                    v = viNew
                } else if l != nil && v == nil {
                    v = viNew
                } else if l != nil, let curV = v, t == 0 {
                    let vStr = jungseong[curV]
                    if let combV = compoundVowels[vStr + j], let cvi = jungseong.firstIndex(of: combV) {
                        v = cvi
                    } else {
                        flush()
                        v = viNew
                    }
                } else if l != nil && v != nil && t > 0 {
                    let curT = jongseong[t]
                    if let (stayT, moveL) = splitFinals[curT] {
                        t = jongseong.firstIndex(of: stayT) ?? 0
                        flush()
                        l = choseong.firstIndex(of: moveL)
                        v = viNew
                    } else {
                        t = 0
                        flush()
                        l = choseong.firstIndex(of: curT)
                        v = viNew
                    }
                } else {
                    flush()
                    v = viNew
                }
            }
        }
        flush()
        return result
    }
}

public enum ClickTypeEuropeanAccents {
    public static let variants: [Character: [String]] = [
        "a": ["à", "â", "ä", "á", "ã", "å", "æ"],
        "e": ["é", "è", "ê", "ë", "€"],
        "i": ["î", "ï", "í", "ì"],
        "o": ["ô", "ö", "ó", "ò", "õ", "œ", "ø"],
        "u": ["ù", "û", "ü", "ú"],
        "c": ["ç", "ć"],
        "n": ["ñ"],
        "s": ["ß", "ś", "š"],
        "y": ["ÿ", "ý"]
    ]

    public static func candidates(for word: String) -> [ClickTypeCandidate] {
        guard !word.isEmpty else { return [] }
        var out: [ClickTypeCandidate] = [
            ClickTypeCandidate(id: 0, word: word, rawKey: word, consumedKeys: word.count, isEnglish: true)
        ]
        if let last = word.lowercased().last, let accs = variants[last] {
            let prefix = String(word.dropLast())
            let isUpper = word.last?.isUppercase == true
            for a in accs {
                let rep = isUpper ? a.uppercased() : a
                out.append(ClickTypeCandidate(id: out.count, word: prefix + rep, rawKey: word, consumedKeys: word.count, isEnglish: true))
            }
        }
        return out
    }
}

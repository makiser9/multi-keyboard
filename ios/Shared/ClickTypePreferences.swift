import Foundation
import UIKit

public enum ClickTypeKeyboardMode: String, CaseIterable, Identifiable {
    case t9Pinyin = "t9_pinyin"
    case qwerty26 = "qwerty_26_pinyin"
    case handwriting = "handwriting"
    case stroke = "stroke"
    case wubi = "wubi"
    case shuangpin = "shuangpin"
    case japanese = "japanese"
    case korean = "korean"
    case european = "european"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .t9Pinyin: return "九宫格拼音"
        case .qwerty26: return "全键盘拼音"
        case .handwriting: return "手写键盘"
        case .stroke: return "笔画键盘"
        case .wubi: return "五笔键盘"
        case .shuangpin: return "双拼键盘"
        case .japanese: return "日本語ローマ字"
        case .korean: return "한국어 두벌식"
        case .european: return "法/西/德重音"
        }
    }

    public var shortBadge: String {
        switch self {
        case .t9Pinyin: return "九宫格"
        case .qwerty26: return "26键"
        case .handwriting: return "写"
        case .stroke: return "ㄥ"
        case .wubi: return "五"
        case .shuangpin: return "双"
        case .japanese: return "あ"
        case .korean: return "한"
        case .european: return "ÀÜÑ"
        }
    }
}

/// ClickType — 双模态本地偏好与沙盒路径解析器（零网络、优雅兼容未开启完全访问态）
public final class ClickTypePreferences {
    public static let shared = ClickTypePreferences()
    public static let appGroupIdentifier = "group.app.clicktype.offline"

    private enum Keys {
        static let themeMode = "clicktype.pref.themeMode"           // "system" | "light" | "dark"
        static let keyboardMode = "clicktype.pref.keyboardMode"
        static let hapticEnabled = "clicktype.pref.hapticEnabled"
        static let localLearnEnabled = "clicktype.pref.localLearnEnabled"
        static let shuangpinEnabled = "clicktype.pref.shuangpinEnabled"
        static let fuzzyPinyinEnabled = "clicktype.pref.fuzzyPinyinEnabled"
        static let inlinePreeditEnabled = "clicktype.pref.inlinePreeditEnabled"
        static let voiceModuleEnabled = "clicktype.pref.voiceModuleEnabled"
        static let autoClearClipboard = "clicktype.pref.autoClearClipboard"
        static let techDomainPackEnabled = "clicktype.pref.techDomainPackEnabled"
        static let liveTranslatePair = "clicktype.pref.liveTranslatePair"
        static let toolbarActions = "clicktype.pref.toolbarActions"
        static let clipboardHistory = "clicktype.pref.clipboardHistory"
        static let pinnedClipboard = "clicktype.pref.pinnedClipboard"
        static let frequentPhrases = "clicktype.pref.frequentPhrases"
        static let recentEmojis = "clicktype.pref.recentEmojis"
        static let voiceMemos = "clicktype.pref.voiceMemos"
    }

    /// 当未开启「允许完全访问」时自动回退至扩展私有 UserDefaults.standard，绝不阻塞或报错
    private var defaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroupIdentifier) ?? .standard
    }

    private init() {
        defaults.register(defaults: [
            Keys.themeMode: "system",
            Keys.keyboardMode: ClickTypeKeyboardMode.t9Pinyin.rawValue,
            Keys.hapticEnabled: true,
            Keys.localLearnEnabled: true,
            Keys.shuangpinEnabled: false,
            Keys.fuzzyPinyinEnabled: true,
            Keys.inlinePreeditEnabled: true,
            Keys.voiceModuleEnabled: true,
            Keys.autoClearClipboard: false,
            Keys.techDomainPackEnabled: false,
            Keys.liveTranslatePair: "zh-en",
            Keys.toolbarActions: ["ai_ask", "live_translate", "clipboard", "emoji", "collapse"],
            Keys.frequentPhrases: [
                "好的，收到，马上处理。",
                "稍等一下，我确认后回复你。",
                "请问方便发一下具体地址和联系方式吗？",
                "辛苦了，谢谢！",
                "我正在开会，稍后回电。"
            ],
            Keys.recentEmojis: ["😀", "😂", "✌️", "😄", "👍", "❤️", "🥹", "🎉", "🔥", "🙏", "✨", "🤔"]
        ])
    }

    public var themeMode: String {
        get { defaults.string(forKey: Keys.themeMode) ?? "system" }
        set { defaults.set(newValue, forKey: Keys.themeMode) }
    }

    public var keyboardMode: ClickTypeKeyboardMode {
        get {
            let raw = defaults.string(forKey: Keys.keyboardMode) ?? ""
            if let m = ClickTypeKeyboardMode(rawValue: raw) {
                return m
            }
            return shuangpinEnabled ? .shuangpin : .t9Pinyin
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.keyboardMode)
            if newValue == .shuangpin {
                defaults.set(true, forKey: Keys.shuangpinEnabled)
            } else if newValue == .qwerty26 || newValue == .t9Pinyin {
                defaults.set(false, forKey: Keys.shuangpinEnabled)
            }
        }
    }

    public var hapticEnabled: Bool {
        get { defaults.bool(forKey: Keys.hapticEnabled) }
        set { defaults.set(newValue, forKey: Keys.hapticEnabled) }
    }

    public var localLearnEnabled: Bool {
        get { defaults.bool(forKey: Keys.localLearnEnabled) }
        set { defaults.set(newValue, forKey: Keys.localLearnEnabled) }
    }

    public var shuangpinEnabled: Bool {
        get { defaults.bool(forKey: Keys.shuangpinEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.shuangpinEnabled)
            if newValue {
                defaults.set(ClickTypeKeyboardMode.shuangpin.rawValue, forKey: Keys.keyboardMode)
            } else if keyboardMode == .shuangpin {
                defaults.set(ClickTypeKeyboardMode.qwerty26.rawValue, forKey: Keys.keyboardMode)
            }
        }
    }

    public var fuzzyPinyinEnabled: Bool {
        get { defaults.bool(forKey: Keys.fuzzyPinyinEnabled) }
        set { defaults.set(newValue, forKey: Keys.fuzzyPinyinEnabled) }
    }

    public var inlinePreeditEnabled: Bool {
        get { defaults.bool(forKey: Keys.inlinePreeditEnabled) }
        set { defaults.set(newValue, forKey: Keys.inlinePreeditEnabled) }
    }

    public var voiceModuleEnabled: Bool {
        get { defaults.bool(forKey: Keys.voiceModuleEnabled) }
        set { defaults.set(newValue, forKey: Keys.voiceModuleEnabled) }
    }

    public var autoClearClipboard: Bool {
        get { defaults.bool(forKey: Keys.autoClearClipboard) }
        set { defaults.set(newValue, forKey: Keys.autoClearClipboard) }
    }

    public var techDomainPackEnabled: Bool {
        get { defaults.bool(forKey: Keys.techDomainPackEnabled) }
        set { defaults.set(newValue, forKey: Keys.techDomainPackEnabled) }
    }

    public var liveTranslatePair: String {
        get { defaults.string(forKey: Keys.liveTranslatePair) ?? "zh-en" }
        set { defaults.set(newValue, forKey: Keys.liveTranslatePair) }
    }

    public var toolbarActions: [String] {
        get { defaults.stringArray(forKey: Keys.toolbarActions) ?? ["ai_ask", "live_translate", "clipboard", "emoji", "collapse"] }
        set { defaults.set(newValue, forKey: Keys.toolbarActions) }
    }

    public var clipboardHistory: [String] {
        get { defaults.stringArray(forKey: Keys.clipboardHistory) ?? [] }
        set { defaults.set(Array(newValue.prefix(24)), forKey: Keys.clipboardHistory) }
    }

    public var pinnedClipboard: [String] {
        get { defaults.stringArray(forKey: Keys.pinnedClipboard) ?? [] }
        set { defaults.set(Array(newValue.prefix(12)), forKey: Keys.pinnedClipboard) }
    }

    public var frequentPhrases: [String] {
        get { defaults.stringArray(forKey: Keys.frequentPhrases) ?? [] }
        set { defaults.set(Array(newValue.prefix(40)), forKey: Keys.frequentPhrases) }
    }

    public var recentEmojis: [String] {
        get { defaults.stringArray(forKey: Keys.recentEmojis) ?? [] }
        set { defaults.set(Array(newValue.prefix(40)), forKey: Keys.recentEmojis) }
    }

    public var voiceMemos: [String] {
        get { defaults.stringArray(forKey: Keys.voiceMemos) ?? [] }
        set { defaults.set(Array(newValue.prefix(30)), forKey: Keys.voiceMemos) }
    }

    public func recordEmojiUse(_ emoji: String) {
        var list = recentEmojis.filter { $0 != emoji }
        list.insert(emoji, at: 0)
        recentEmojis = list
    }

    public func recordClipboardItem(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 500 else { return }
        var hist = clipboardHistory.filter { $0 != trimmed }
        hist.insert(trimmed, at: 0)
        clipboardHistory = hist
    }

    /// 解析只读词库镜像 `clicktype.pkdict` 路径（直接打包在 Bundle 内，无需完全访问即可 mmap）
    public func bundledPKDictPath() -> String? {
        if let path = Bundle.main.path(forResource: "clicktype", ofType: "pkdict") {
            return path
        }
        return nil
    }

    /// 解析用户动态词频 WAL 路径：开启完全访问时优先走本地 App Group 容器，未开启时无缝回退至私有沙盒目录
    public func userWalFileURL(hasFullAccess: Bool = true) -> URL {
        if hasFullAccess,
           let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier) {
            return groupURL.appendingPathComponent("clicktype_user.wal")
        }
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docDir.appendingPathComponent("clicktype_user.wal")
    }
}

/// ClickType — Zinc 极简黑白灰配色系统（除配色采用素白/墨黑极简无彩色外，交互与布局对齐完整微信输入法规范）
public enum ClickTypePalette {
    public static func appBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x09/255, green: 0x09/255, blue: 0x0B/255, alpha: 1)
             : UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 1)
    }
    public static func keyboardBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x16/255, green: 0x16/255, blue: 0x18/255, alpha: 1)
             : UIColor(red: 0xE6/255, green: 0xE6/255, blue: 0xEB/255, alpha: 1)
    }
    public static func letterKeyBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x36/255, green: 0x36/255, blue: 0x3A/255, alpha: 1)
             : .white
    }
    public static func funcKeyBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x26/255, green: 0x26/255, blue: 0x2A/255, alpha: 1)
             : UIColor(red: 0xCE/255, green: 0xD0/255, blue: 0xD8/255, alpha: 1)
    }
    public static func activeSyllableBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x4E/255, green: 0x4E/255, blue: 0x55/255, alpha: 1)
             : UIColor(red: 0xB8/255, green: 0xBB/255, blue: 0xC4/255, alpha: 1)
    }
    public static func toolbarCircleBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x2A/255, green: 0x2A/255, blue: 0x2E/255, alpha: 1)
             : .white
    }
    public static func returnKeyBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 1)
             : UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
    }
    public static func returnKeyForeground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
             : .white
    }
    public static func firstCandidatePillBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 0.16)
             : UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 0.10)
    }
    public static func firstCandidateForeground(dark: Bool) -> UIColor {
        dark ? .white
             : UIColor(red: 0x09/255, green: 0x09/255, blue: 0x0B/255, alpha: 1)
    }
    public static func keyForeground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 1)
             : UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
    }
    public static func mutedForeground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x9E/255, green: 0x9E/255, blue: 0xA8/255, alpha: 1)
             : UIColor(red: 0x6E/255, green: 0x70/255, blue: 0x79/255, alpha: 1)
    }
    public static func popupBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x48/255, green: 0x48/255, blue: 0x4E/255, alpha: 1)
             : .white
    }
    public static func cardBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x22/255, green: 0x22/255, blue: 0x26/255, alpha: 1)
             : UIColor(red: 0xF7/255, green: 0xF7/255, blue: 0xFA/255, alpha: 1)
    }
    public static func divider(dark: Bool) -> UIColor {
        dark ? UIColor(white: 1.0, alpha: 0.08)
             : UIColor(white: 0.0, alpha: 0.08)
    }
    public static func keyBorder(dark: Bool) -> UIColor {
        dark ? UIColor(white: 1.0, alpha: 0.08)
             : UIColor(white: 0.0, alpha: 0.05)
    }
}

/// ClickType — 零延迟刚性触觉反馈引擎（预热 Taptic Engine + `.rigid` 机械微动短脉冲 + 14ms 防堆叠滤波，干净利落、反馈结实）
@MainActor
public final class ClickTypeHaptics {
    public static let shared = ClickTypeHaptics()

    private let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let selectionGen = UISelectionFeedbackGenerator()
    private var lastPulseUptime: TimeInterval = 0

    private init() {}

    /// 键盘出现或手指刚接触屏幕时预唤醒线性马达，消除首键 15ms 启动迟滞
    public func prepareAll() {
        guard ClickTypePreferences.shared.hapticEnabled else { return }
        rigidGen.prepare()
        mediumGen.prepare()
        selectionGen.prepare()
    }

    /// 常规字母 / 九宫格 / 符号键按下：短促结实的刚性单周期微动（干净利落不拖泥带水）
    public func keyTap() {
        guard ClickTypePreferences.shared.hapticEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPulseUptime >= 0.014 else { return }
        lastPulseUptime = now
        rigidGen.impactOccurred(intensity: 0.90)
        rigidGen.prepare()
    }

    /// 功能键（Shift / 123 / 退格首击 / 中英切换 / 面板切换）：满强度清脆刚性点击
    public func functionTap() {
        guard ClickTypePreferences.shared.hapticEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPulseUptime >= 0.012 else { return }
        lastPulseUptime = now
        rigidGen.impactOccurred(intensity: 1.0)
        rigidGen.prepare()
    }

    /// 确认上屏 / 回车 / 长按触发语音或上标：扎实沉稳的确认反馈
    public func commitTap() {
        guard ClickTypePreferences.shared.hapticEnabled else { return }
        lastPulseUptime = ProcessInfo.processInfo.systemUptime
        mediumGen.impactOccurred(intensity: 0.92)
        mediumGen.prepare()
    }

    /// 长按退格连续删除棘轮刻度反馈
    public func repeatDeleteTick() {
        guard ClickTypePreferences.shared.hapticEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPulseUptime >= 0.025 else { return }
        lastPulseUptime = now
        rigidGen.impactOccurred(intensity: 0.65)
        rigidGen.prepare()
    }

    /// 空格滑块移动光标 / 下滑锁定上标 / 音节筛选切换：精准棘轮档位感
    public func selectionTick() {
        guard ClickTypePreferences.shared.hapticEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPulseUptime >= 0.016 else { return }
        lastPulseUptime = now
        selectionGen.selectionChanged()
        selectionGen.prepare()
    }
}

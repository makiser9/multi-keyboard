import Foundation
import UIKit

/// ClickType — 双模态本地偏好与沙盒路径解析器（零网络、优雅兼容未开启完全访问态）
public final class ClickTypePreferences {
    public static let shared = ClickTypePreferences()
    public static let appGroupIdentifier = "group.app.clicktype.offline"

    private enum Keys {
        static let themeMode = "clicktype.pref.themeMode"           // 外观："system" | "light" | "dark"
        static let themeID = "clicktype.pref.themeID"               // 主题：ClickTypeThemeID.rawValue
        static let hapticEnabled = "clicktype.pref.hapticEnabled"
        static let localLearnEnabled = "clicktype.pref.localLearnEnabled"
        static let shuangpinEnabled = "clicktype.pref.shuangpinEnabled"
        static let fuzzyEnabled = "clicktype.pref.fuzzyEnabled"
        static let keyboardLayout = "clicktype.pref.keyboardLayout"   // "qwerty" | "t9"
        static let voiceModuleEnabled = "clicktype.pref.voiceModuleEnabled"
        static let autoClearClipboard = "clicktype.pref.autoClearClipboard"
        static let techDomainPackEnabled = "clicktype.pref.techDomainPackEnabled"
    }

    /// App Group 共享偏好。未开启「允许完全访问」时键盘扩展读不到主应用写入的值，也可能写不进去
    private let groupDefaults: UserDefaults? = UserDefaults(suiteName: ClickTypePreferences.appGroupIdentifier)

    private var defaults: UserDefaults {
        groupDefaults ?? .standard
    }

    private init() {
        defaults.register(defaults: [
            Keys.hapticEnabled: true,
            Keys.localLearnEnabled: true,
            Keys.shuangpinEnabled: false,
            Keys.voiceModuleEnabled: true,
            Keys.autoClearClipboard: false,
            Keys.techDomainPackEnabled: false
        ])
    }

    /// 外观与主题两项采用「共享容器 + 进程私有」双写：
    /// 这样即使未开启完全访问，在键盘内切换的主题也能在扩展私有沙盒里保存下来
    /// 两处都带写入时间戳，读取时以最新一次写入为准（共享容器写入被系统丢弃时，私有值不会被旧的共享值盖住）
    private func dualString(forKey key: String) -> String? {
        let local = UserDefaults.standard
        let groupValue = groupDefaults?.string(forKey: key)
        let localValue = local.string(forKey: key)
        guard let groupValue else { return localValue }
        guard let localValue else { return groupValue }
        let groupStamp = groupDefaults?.double(forKey: key + ".updatedAt") ?? 0
        let localStamp = local.double(forKey: key + ".updatedAt")
        return localStamp > groupStamp ? localValue : groupValue
    }

    private func setDualString(_ value: String, forKey key: String) {
        let stamp = Date().timeIntervalSince1970
        groupDefaults?.set(value, forKey: key)
        groupDefaults?.set(stamp, forKey: key + ".updatedAt")
        UserDefaults.standard.set(value, forKey: key)
        UserDefaults.standard.set(stamp, forKey: key + ".updatedAt")
    }

    /// 外观模式："system"（跟随系统）| "light" | "dark"
    public var themeMode: String {
        get { dualString(forKey: Keys.themeMode) ?? "system" }
        set { setDualString(newValue, forKey: Keys.themeMode) }
    }

    public var themeID: ClickTypeThemeID {
        get { dualString(forKey: Keys.themeID).flatMap(ClickTypeThemeID.init(rawValue:)) ?? .classic }
        set { setDualString(newValue.rawValue, forKey: Keys.themeID) }
    }

    /// 结合外观偏好与系统明暗，解析出当前应使用的主题参数
    public func resolvedTheme(systemIsDark: Bool) -> ClickTypeTheme {
        let dark: Bool
        switch themeMode {
        case "dark": dark = true
        case "light": dark = false
        default: dark = systemIsDark
        }
        return ClickTypeTheme.resolve(id: themeID, dark: dark)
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
        set { defaults.set(newValue, forKey: Keys.shuangpinEnabled) }
    }

    /// 模糊音（z/zh、c/ch、s/sh、n/l、前后鼻音）。默认关闭：开启后会让精确拼写的候选略微靠后
    public var fuzzyEnabled: Bool {
        get { defaults.bool(forKey: Keys.fuzzyEnabled) }
        set { defaults.set(newValue, forKey: Keys.fuzzyEnabled) }
    }

    /// 中文键盘布局：九键或全键盘。与主题一样双写，保证键盘内长按「中/英」切换在未开启完全访问时也能保存
    public var t9Enabled: Bool {
        get { dualString(forKey: Keys.keyboardLayout) == "t9" }
        set { setDualString(newValue ? "t9" : "qwerty", forKey: Keys.keyboardLayout) }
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

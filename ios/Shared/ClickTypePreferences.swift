import Foundation
import UIKit

/// ClickType — 双模态本地偏好与沙盒路径解析器（零网络、优雅兼容未开启完全访问态）
public final class ClickTypePreferences {
    public static let shared = ClickTypePreferences()
    public static let appGroupIdentifier = "group.app.clicktype.offline"

    private enum Keys {
        static let themeMode = "clicktype.pref.themeMode"           // "system" | "light" | "dark"
        static let hapticEnabled = "clicktype.pref.hapticEnabled"
        static let localLearnEnabled = "clicktype.pref.localLearnEnabled"
        static let shuangpinEnabled = "clicktype.pref.shuangpinEnabled"
        static let voiceModuleEnabled = "clicktype.pref.voiceModuleEnabled"
        static let autoClearClipboard = "clicktype.pref.autoClearClipboard"
        static let techDomainPackEnabled = "clicktype.pref.techDomainPackEnabled"
    }

    /// 当未开启「允许完全访问」时自动回退至扩展私有 UserDefaults.standard，绝不阻塞或报错
    private var defaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroupIdentifier) ?? .standard
    }

    private init() {
        defaults.register(defaults: [
            Keys.themeMode: "system",
            Keys.hapticEnabled: true,
            Keys.localLearnEnabled: true,
            Keys.shuangpinEnabled: false,
            Keys.voiceModuleEnabled: true,
            Keys.autoClearClipboard: false,
            Keys.techDomainPackEnabled: false
        ])
    }

    public var themeMode: String {
        get { defaults.string(forKey: Keys.themeMode) ?? "system" }
        set { defaults.set(newValue, forKey: Keys.themeMode) }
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

/// ClickType — Zinc 极简配色系统（100% 复刻 HTML 原型 #F4F4F5 素白 / #09090B 墨黑）
public enum ClickTypePalette {
    public static func appBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x09/255, green: 0x09/255, blue: 0x0B/255, alpha: 1)
             : UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 1)
    }
    public static func keyboardBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x16/255, green: 0x16/255, blue: 0x18/255, alpha: 1)
             : UIColor(red: 0xEC/255, green: 0xEC/255, blue: 0xEF/255, alpha: 1)
    }
    public static func letterKeyBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x3A/255, green: 0x3A/255, blue: 0x3E/255, alpha: 1)
             : .white
    }
    public static func funcKeyBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x2A/255, green: 0x2A/255, blue: 0x2E/255, alpha: 1)
             : UIColor(red: 0xD8/255, green: 0xD8/255, blue: 0xDE/255, alpha: 1)
    }
    public static func returnKeyBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 1)
             : UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
    }
    public static func returnKeyForeground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
             : .white
    }
    public static func keyForeground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255, alpha: 1)
             : UIColor(red: 0x18/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
    }
    public static func mutedForeground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0xA1/255, green: 0xA1/255, blue: 0xAA/255, alpha: 1)
             : UIColor(red: 0x71/255, green: 0x71/255, blue: 0x7A/255, alpha: 1)
    }
    public static func popupBackground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0x48/255, green: 0x48/255, blue: 0x4D/255, alpha: 1)
             : .white
    }
    public static func divider(dark: Bool) -> UIColor {
        dark ? UIColor(white: 1.0, alpha: 0.08)
             : UIColor(white: 0.0, alpha: 0.08)
    }
}

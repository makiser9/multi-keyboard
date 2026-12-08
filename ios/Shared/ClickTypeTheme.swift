import UIKit

/// ClickType 主题标识：三套风格，各自带浅色 / 深色两种外观
public enum ClickTypeThemeID: String, CaseIterable, Identifiable {
    /// 经典：贴近 iOS 系统键盘的灰阶层级与系统蓝强调色
    case classic
    /// 素墨：品牌 Zinc 单色，细描边、无色彩干扰
    case ink
    /// 极光：柔和渐变底 + 半透明键帽 + 靛紫强调色
    case aurora

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: return "经典"
        case .ink: return "素墨"
        case .aurora: return "极光"
        }
    }

    public var tagline: String {
        switch self {
        case .classic: return "系统键盘的层级、配色与字体，熟悉、耐看"
        case .ink: return "黑白单色、衬线与宋体、细线图标，安静不打扰"
        case .aurora: return "柔和渐变、半透明键帽与圆体字，轻盈通透"
        }
    }

    public var next: ClickTypeThemeID {
        let all = ClickTypeThemeID.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// 一套已解析（主题 × 明暗）的键盘视觉参数。键盘扩展与主应用预览共用同一份数据，保证所见即所得
public struct ClickTypeTheme {
    public let id: ClickTypeThemeID
    public let isDark: Bool

    /// 背景自上而下渐变；两色相同即为纯色
    public let backgroundTop: UIColor
    public let backgroundBottom: UIColor

    /// 字符键（字母 / 符号 / 空格）
    public let keyFill: UIColor
    public let keyPressedFill: UIColor
    public let keyText: UIColor

    /// 功能键（Shift / 退格 / 123 / 中英）
    public let functionKeyFill: UIColor
    public let functionKeyPressedFill: UIColor
    public let functionKeyText: UIColor

    /// 强调键（发送 / 搜索 / 前往）与高亮元素
    public let accentFill: UIColor
    public let accentText: UIColor

    /// 次级文字（空格键标注、拼音串、图标）
    public let secondaryText: UIColor
    public let separator: UIColor

    /// 键帽描边与投影
    public let keyStroke: UIColor
    public let keyStrokeWidth: CGFloat
    public let keyShadow: UIColor
    public let keyShadowBlur: CGFloat
    public let keyCornerRadius: CGFloat

    /// 按键气泡（必须为不透明色）
    public let calloutFill: UIColor

    /// 首选候选词高亮底
    public let candidateHighlightFill: UIColor

    public var hasGradientBackground: Bool { backgroundTop != backgroundBottom }

    public static func resolve(id: ClickTypeThemeID, dark: Bool) -> ClickTypeTheme {
        switch (id, dark) {
        case (.classic, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xD1D4DA), backgroundBottom: rgb(0xD1D4DA),
                keyFill: .white, keyPressedFill: rgb(0xE6E8EC), keyText: .black,
                functionKeyFill: rgb(0xABB0BB), functionKeyPressedFill: .white, functionKeyText: .black,
                accentFill: rgb(0x007AFF), accentText: .white,
                secondaryText: rgb(0x3C3C43, 0.6), separator: rgb(0x000000, 0.12),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: rgb(0x000000, 0.30), keyShadowBlur: 0,
                keyCornerRadius: 5.5,
                calloutFill: .white,
                candidateHighlightFill: .white
            )
        case (.classic, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundTop: rgb(0x242426), backgroundBottom: rgb(0x242426),
                keyFill: rgb(0x6B6B6E), keyPressedFill: rgb(0x55555A), keyText: .white,
                functionKeyFill: rgb(0x47474A), functionKeyPressedFill: rgb(0x6B6B6E), functionKeyText: .white,
                accentFill: rgb(0x0A84FF), accentText: .white,
                secondaryText: rgb(0xEBEBF5, 0.6), separator: rgb(0xFFFFFF, 0.12),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: rgb(0x000000, 0.45), keyShadowBlur: 0,
                keyCornerRadius: 5.5,
                calloutFill: rgb(0x8A8A8E),
                candidateHighlightFill: rgb(0x6B6B6E)
            )
        case (.ink, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xF4F4F5), backgroundBottom: rgb(0xF4F4F5),
                keyFill: .white, keyPressedFill: rgb(0xE4E4E7), keyText: rgb(0x18181B),
                functionKeyFill: rgb(0xE4E4E7), functionKeyPressedFill: .white, functionKeyText: rgb(0x18181B),
                accentFill: rgb(0x18181B), accentText: .white,
                secondaryText: rgb(0x71717A), separator: rgb(0x000000, 0.08),
                keyStroke: rgb(0x000000, 0.09), keyStrokeWidth: 0.5,
                keyShadow: rgb(0x000000, 0.07), keyShadowBlur: 2,
                keyCornerRadius: 8,
                calloutFill: .white,
                candidateHighlightFill: .white
            )
        case (.ink, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundTop: rgb(0x09090B), backgroundBottom: rgb(0x09090B),
                keyFill: rgb(0x27272A), keyPressedFill: rgb(0x3F3F46), keyText: rgb(0xFAFAFA),
                functionKeyFill: rgb(0x18181B), functionKeyPressedFill: rgb(0x3F3F46), functionKeyText: rgb(0xFAFAFA),
                accentFill: rgb(0xFAFAFA), accentText: rgb(0x18181B),
                secondaryText: rgb(0xA1A1AA), separator: rgb(0xFFFFFF, 0.10),
                keyStroke: rgb(0xFFFFFF, 0.09), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 8,
                calloutFill: rgb(0x3F3F46),
                candidateHighlightFill: rgb(0x27272A)
            )
        case (.aurora, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xE2EBFF), backgroundBottom: rgb(0xEEE4FB),
                keyFill: rgb(0xFFFFFF, 0.84), keyPressedFill: rgb(0xFFFFFF, 0.55), keyText: rgb(0x1C1B3A),
                functionKeyFill: rgb(0xFFFFFF, 0.40), functionKeyPressedFill: rgb(0xFFFFFF, 0.90), functionKeyText: rgb(0x1C1B3A),
                accentFill: rgb(0x5E5CE6), accentText: .white,
                secondaryText: rgb(0x1C1B3A, 0.55), separator: rgb(0x1C1B3A, 0.10),
                keyStroke: rgb(0xFFFFFF, 0.70), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 10,
                calloutFill: .white,
                candidateHighlightFill: rgb(0xFFFFFF, 0.84)
            )
        case (.aurora, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundTop: rgb(0x10143A), backgroundBottom: rgb(0x26123C),
                keyFill: rgb(0xFFFFFF, 0.15), keyPressedFill: rgb(0xFFFFFF, 0.28), keyText: .white,
                functionKeyFill: rgb(0xFFFFFF, 0.07), functionKeyPressedFill: rgb(0xFFFFFF, 0.24), functionKeyText: .white,
                accentFill: rgb(0x7D7AFF), accentText: .white,
                secondaryText: rgb(0xFFFFFF, 0.60), separator: rgb(0xFFFFFF, 0.12),
                keyStroke: rgb(0xFFFFFF, 0.10), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 10,
                calloutFill: rgb(0x4B4878),
                candidateHighlightFill: rgb(0xFFFFFF, 0.15)
            )
        }
    }

    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

// MARK: - 字体与图标
//
// 每套主题有自己的字形气质，颜色之外也靠字体区分：
//   经典 — 系统默认 SF + 苹方，和系统键盘一致
//   素墨 — 衬线体 New York，中文优先宋体（设备没有宋体时自动回退苹方），图标用细线
//   极光 — 圆体 SF Rounded，图标略加粗，和圆润的键帽呼应
public extension ClickTypeTheme {
    var fontDesign: UIFontDescriptor.SystemDesign {
        switch id {
        case .classic: return .default
        case .ink: return .serif
        case .aurora: return .rounded
        }
    }

    /// SF Symbols 的线条粗细，与该主题的文字笔画相称
    var symbolWeight: UIImage.SymbolWeight {
        switch id {
        case .classic: return .regular
        case .ink: return .light
        case .aurora: return .medium
        }
    }

    /// 取本主题的字体。键盘每次重绘都会调用，结果按（主题、字号、字重）缓存
    func font(ofSize size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let cacheKey = "\(id.rawValue)|\(size)|\(weight.rawValue)"
        if let cached = ClickTypeFontCache.fonts[cacheKey] { return cached }

        var descriptor = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        if let designed = descriptor.withDesign(fontDesign) {
            descriptor = designed
        }
        if id == .ink {
            // 衬线体不含汉字：把宋体排在回退链最前，汉字与拉丁字母的气质才一致
            let songti = UIFontDescriptor(fontAttributes: [.family: "Songti SC"])
            descriptor = descriptor.addingAttributes([.cascadeList: [songti]])
        }
        let font = UIFont(descriptor: descriptor, size: size)
        ClickTypeFontCache.fonts[cacheKey] = font
        return font
    }

    func symbolConfiguration(pointSize: CGFloat) -> UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(pointSize: pointSize, weight: symbolWeight)
    }
}

/// 只在主线程（绘制与布局）读写
private enum ClickTypeFontCache {
    static var fonts: [String: UIFont] = [:]
}

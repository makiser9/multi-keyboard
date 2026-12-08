import UIKit

/// ClickType 主题标识：九套风格。前六套各自带浅色 / 深色两种外观；浅粉、浅黄、浅绿是浅色系主题，深色模式下也保持浅色
public enum ClickTypeThemeID: String, CaseIterable, Identifiable {
    /// 经典：贴近 iOS 系统键盘的灰阶层级与系统蓝强调色
    case classic
    /// 素墨：品牌 Zinc 单色，细描边、无色彩干扰
    case ink
    /// 极光：柔和渐变底 + 半透明键帽 + 靛紫强调色
    case aurora
    /// 炭：深炭灰底、无边框的微背景块键位、哑琥珀强调色
    case carbon
    /// 纸：暖白底、不填色的键位只用细线分隔、灰青强调色
    case paper
    /// 铝：铝灰底、细内描边键位、陶橙强调色
    case aluminum
    /// 浅粉：压暗的灰粉
    case blush
    /// 浅黄：压暗的灰黄
    case butter
    /// 浅绿：压暗的灰绿
    case mint

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: return "经典"
        case .ink: return "素墨"
        case .aurora: return "极光"
        case .carbon: return "炭"
        case .paper: return "纸"
        case .aluminum: return "铝"
        case .blush: return "浅粉"
        case .butter: return "浅黄"
        case .mint: return "浅绿"
        }
    }

    public var tagline: String {
        switch self {
        case .classic: return "系统键盘的层级与配色，熟悉、耐看"
        case .ink: return "黑白单色、细线图标，安静不打扰"
        case .aurora: return "柔和渐变、半透明键帽，轻盈通透"
        case .carbon: return "深炭灰，无边框键位，哑琥珀强调"
        case .paper: return "暖白，细线分隔，灰青强调"
        case .aluminum: return "铝灰，细描边键位，陶橙强调"
        case .blush: return "灰粉，低饱和、不刺眼"
        case .butter: return "灰黄，低饱和、不刺眼"
        case .mint: return "灰绿，低饱和、不刺眼"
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
        case (.carbon, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundTop: rgb(0x111214), backgroundBottom: rgb(0x111214),
                keyFill: rgb(0x1A1C1F), keyPressedFill: rgb(0x26282C), keyText: rgb(0xEAEAE6),
                functionKeyFill: rgb(0x15171A), functionKeyPressedFill: rgb(0x222428), functionKeyText: rgb(0xEAEAE6),
                accentFill: rgb(0xB8895A), accentText: rgb(0x111214),
                secondaryText: rgb(0x8B8D91), separator: rgb(0xEAEAE6, 0.08),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 4,
                calloutFill: rgb(0x2A2D31),
                candidateHighlightFill: rgb(0x1A1C1F)
            )
        case (.carbon, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xE9E9E6), backgroundBottom: rgb(0xE9E9E6),
                keyFill: rgb(0xF4F4F1), keyPressedFill: rgb(0xDCDCD8), keyText: rgb(0x1A1C1F),
                functionKeyFill: rgb(0xE1E1DD), functionKeyPressedFill: rgb(0xF4F4F1), functionKeyText: rgb(0x1A1C1F),
                accentFill: rgb(0x9A6F42), accentText: rgb(0xE9E9E6),
                secondaryText: rgb(0x6E7074), separator: rgb(0x1A1C1F, 0.10),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 4,
                calloutFill: rgb(0xFBFBF9),
                candidateHighlightFill: rgb(0xF4F4F1)
            )
        case (.paper, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xF2F0EB), backgroundBottom: rgb(0xF2F0EB),
                keyFill: rgb(0xF2F0EB), keyPressedFill: rgb(0xE6E3DC), keyText: rgb(0x1A1C1F),
                functionKeyFill: rgb(0xF2F0EB), functionKeyPressedFill: rgb(0xE6E3DC), functionKeyText: rgb(0x1A1C1F),
                accentFill: rgb(0x5F7A78), accentText: rgb(0xF2F0EB),
                secondaryText: rgb(0x7C7A75), separator: rgb(0x1A1C1F, 0.10),
                keyStroke: rgb(0x1A1C1F, 0.10), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 2,
                calloutFill: rgb(0xF8F7F3),
                candidateHighlightFill: rgb(0xF8F7F3)
            )
        case (.paper, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundTop: rgb(0x151412), backgroundBottom: rgb(0x151412),
                keyFill: rgb(0x151412), keyPressedFill: rgb(0x24221F), keyText: rgb(0xEAE8E1),
                functionKeyFill: rgb(0x151412), functionKeyPressedFill: rgb(0x24221F), functionKeyText: rgb(0xEAE8E1),
                accentFill: rgb(0x7E9A97), accentText: rgb(0x151412),
                secondaryText: rgb(0x8F8C85), separator: rgb(0xEAE8E1, 0.10),
                keyStroke: rgb(0xEAE8E1, 0.10), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 2,
                calloutFill: rgb(0x24221F),
                candidateHighlightFill: rgb(0x1D1C19)
            )
        case (.aluminum, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xD4D5D2), backgroundBottom: rgb(0xD4D5D2),
                keyFill: rgb(0xDEDFDC), keyPressedFill: rgb(0xC8C9C6), keyText: rgb(0x111214),
                functionKeyFill: rgb(0xD9DAD7), functionKeyPressedFill: rgb(0xC8C9C6), functionKeyText: rgb(0x111214),
                accentFill: rgb(0xA5563C), accentText: rgb(0xD4D5D2),
                secondaryText: rgb(0x5E6062), separator: rgb(0x111214, 0.12),
                keyStroke: rgb(0x111214, 0.12), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 6,
                calloutFill: rgb(0xE8E9E6),
                candidateHighlightFill: rgb(0xDEDFDC)
            )
        case (.aluminum, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundTop: rgb(0x2B2C2E), backgroundBottom: rgb(0x2B2C2E),
                keyFill: rgb(0x333437), keyPressedFill: rgb(0x3F4043), keyText: rgb(0xEAEAE6),
                functionKeyFill: rgb(0x2F3032), functionKeyPressedFill: rgb(0x3F4043), functionKeyText: rgb(0xEAEAE6),
                accentFill: rgb(0xC77A60), accentText: rgb(0x2B2C2E),
                secondaryText: rgb(0x9A9C9F), separator: rgb(0xEAEAE6, 0.10),
                keyStroke: rgb(0xEAEAE6, 0.10), keyStrokeWidth: 0.5,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 6,
                calloutFill: rgb(0x44464A),
                candidateHighlightFill: rgb(0x333437)
            )
        case (.blush, _):
            // 浅色系主题：深色模式下也用同一套浅色
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xDCCFCB), backgroundBottom: rgb(0xDCCFCB),
                keyFill: rgb(0xEBE2DF), keyPressedFill: rgb(0xCDBFBA), keyText: rgb(0x3A302E),
                functionKeyFill: rgb(0xCFC1BC), functionKeyPressedFill: rgb(0xEBE2DF), functionKeyText: rgb(0x3A302E),
                accentFill: rgb(0xB99A92), accentText: rgb(0x3A302E),
                secondaryText: rgb(0x3A302E, 0.55), separator: rgb(0x3A302E, 0.10),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 8,
                calloutFill: rgb(0xEBE2DF),
                candidateHighlightFill: rgb(0xEBE2DF)
            )
        case (.butter, _):
            // 浅色系主题：深色模式下也用同一套浅色
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xDDD6BE), backgroundBottom: rgb(0xDDD6BE),
                keyFill: rgb(0xECE7D6), keyPressedFill: rgb(0xCFC7AC), keyText: rgb(0x3A3526),
                functionKeyFill: rgb(0xD0C8AD), functionKeyPressedFill: rgb(0xECE7D6), functionKeyText: rgb(0x3A3526),
                accentFill: rgb(0xBBA970), accentText: rgb(0x3A3526),
                secondaryText: rgb(0x3A3526, 0.55), separator: rgb(0x3A3526, 0.10),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 8,
                calloutFill: rgb(0xECE7D6),
                candidateHighlightFill: rgb(0xECE7D6)
            )
        case (.mint, _):
            // 浅色系主题：深色模式下也用同一套浅色
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundTop: rgb(0xCBD5CB), backgroundBottom: rgb(0xCBD5CB),
                keyFill: rgb(0xDEE5DD), keyPressedFill: rgb(0xBAC6BA), keyText: rgb(0x2B352D),
                functionKeyFill: rgb(0xBCC8BC), functionKeyPressedFill: rgb(0xDEE5DD), functionKeyText: rgb(0x2B352D),
                accentFill: rgb(0x8FA892), accentText: rgb(0x2B352D),
                secondaryText: rgb(0x2B352D, 0.55), separator: rgb(0x2B352D, 0.10),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyShadow: .clear, keyShadowBlur: 0,
                keyCornerRadius: 8,
                calloutFill: rgb(0xDEE5DD),
                candidateHighlightFill: rgb(0xDEE5DD)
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
// 三套主题的文字统一用苹方（PingFang SC），拉丁字母和数字也用苹方自带的字形。
// 主题之间只靠颜色、键形和图标线条粗细区分
public extension ClickTypeTheme {
    /// SF Symbols 的线条粗细，与该主题的文字笔画相称
    var symbolWeight: UIImage.SymbolWeight {
        switch id {
        case .classic: return .regular
        case .ink: return .light
        case .aurora: return .medium
        case .carbon, .aluminum, .blush, .butter, .mint: return .regular
        case .paper: return .light
        }
    }

    /// 取键盘字体。键盘每次重绘都会调用，结果按（字号、字重）缓存
    func font(ofSize size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let cacheKey = "\(size)|\(weight.rawValue)"
        if let cached = ClickTypeFontCache.fonts[cacheKey] { return cached }

        // 苹方只有六档字重，比 semibold 更粗的一律用 Semibold
        let face: String
        switch weight {
        case .ultraLight: face = "PingFangSC-Ultralight"
        case .thin: face = "PingFangSC-Thin"
        case .light: face = "PingFangSC-Light"
        case .regular: face = "PingFangSC-Regular"
        case .medium: face = "PingFangSC-Medium"
        default: face = "PingFangSC-Semibold"
        }
        let font = UIFont(name: face, size: size) ?? UIFont.systemFont(ofSize: size, weight: weight)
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

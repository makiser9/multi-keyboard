import UIKit

/// ClickType 主题标识：三种机身饰面，各自带浅色 / 深色两种外观。
/// 全部是中性色，每套只有一个低饱和强调色，只用在按下态与当前焦点上。
public enum ClickTypeThemeID: String, CaseIterable, Identifiable {
    /// 炭：深炭灰底、无边框的微背景块键位
    case carbon
    /// 纸：暖白底、不填色的键位，只用细线分隔
    case paper
    /// 铝：铝灰底、细内描边键位
    case aluminum

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .carbon: return "炭"
        case .paper: return "纸"
        case .aluminum: return "铝"
        }
    }

    public var tagline: String {
        switch self {
        case .carbon: return "深炭灰，无边框键位，哑琥珀强调"
        case .paper: return "暖白，细线分隔，灰青强调"
        case .aluminum: return "铝灰，细描边键位，陶橙强调"
        }
    }

    public var next: ClickTypeThemeID {
        let all = ClickTypeThemeID.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// 一套已解析（主题 × 明暗）的键盘视觉参数。键盘扩展与主应用预览共用同一份数据，保证所见即所得。
/// 纯平：没有渐变、没有投影、没有半透明叠层；层级只靠 2%–5% 的明度差和 0.5pt 细线
public struct ClickTypeTheme {
    public let id: ClickTypeThemeID
    public let isDark: Bool

    public let backgroundColor: UIColor

    /// 字符键（字母 / 符号 / 空格）
    public let keyFill: UIColor
    public let keyPressedFill: UIColor
    public let keyText: UIColor

    /// 功能键（Shift / 退格 / 123 / 中英 / 确认），与字符键只差一点明度
    public let functionKeyFill: UIColor
    public let functionKeyPressedFill: UIColor
    public let functionKeyText: UIColor

    /// 唯一的强调色：只用于按下态、当前焦点、正在进行的状态
    public let accent: UIColor

    /// 次级文字（空格键标注、拼音串、图标）
    public let secondaryText: UIColor
    public let separator: UIColor

    /// 键位内描边
    public let keyStroke: UIColor
    public let keyStrokeWidth: CGFloat
    public let keyCornerRadius: CGFloat

    /// 按键气泡（必须为不透明色）
    public let calloutFill: UIColor

    /// 首选候选词底
    public let candidateHighlightFill: UIColor

    public static func resolve(id: ClickTypeThemeID, dark: Bool) -> ClickTypeTheme {
        switch (id, dark) {
        case (.carbon, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundColor: rgb(0x111214),
                keyFill: rgb(0x1A1C1F), keyPressedFill: rgb(0x26282C), keyText: rgb(0xEAEAE6),
                functionKeyFill: rgb(0x15171A), functionKeyPressedFill: rgb(0x222428), functionKeyText: rgb(0xEAEAE6),
                accent: rgb(0xB8895A),
                secondaryText: rgb(0x8B8D91), separator: rgb(0xEAEAE6, 0.08),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyCornerRadius: 4,
                calloutFill: rgb(0x2A2D31),
                candidateHighlightFill: rgb(0x1A1C1F)
            )
        case (.carbon, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundColor: rgb(0xE9E9E6),
                keyFill: rgb(0xF4F4F1), keyPressedFill: rgb(0xDCDCD8), keyText: rgb(0x1A1C1F),
                functionKeyFill: rgb(0xE1E1DD), functionKeyPressedFill: rgb(0xF4F4F1), functionKeyText: rgb(0x1A1C1F),
                accent: rgb(0x9A6F42),
                secondaryText: rgb(0x6E7074), separator: rgb(0x1A1C1F, 0.10),
                keyStroke: .clear, keyStrokeWidth: 0,
                keyCornerRadius: 4,
                calloutFill: rgb(0xFBFBF9),
                candidateHighlightFill: rgb(0xF4F4F1)
            )
        case (.paper, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundColor: rgb(0xF2F0EB),
                keyFill: rgb(0xF2F0EB), keyPressedFill: rgb(0xE6E3DC), keyText: rgb(0x1A1C1F),
                functionKeyFill: rgb(0xF2F0EB), functionKeyPressedFill: rgb(0xE6E3DC), functionKeyText: rgb(0x1A1C1F),
                accent: rgb(0x5F7A78),
                secondaryText: rgb(0x7C7A75), separator: rgb(0x1A1C1F, 0.10),
                keyStroke: rgb(0x1A1C1F, 0.10), keyStrokeWidth: 0.5,
                keyCornerRadius: 2,
                calloutFill: rgb(0xF8F7F3),
                candidateHighlightFill: rgb(0xF8F7F3)
            )
        case (.paper, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundColor: rgb(0x151412),
                keyFill: rgb(0x151412), keyPressedFill: rgb(0x24221F), keyText: rgb(0xEAE8E1),
                functionKeyFill: rgb(0x151412), functionKeyPressedFill: rgb(0x24221F), functionKeyText: rgb(0xEAE8E1),
                accent: rgb(0x7E9A97),
                secondaryText: rgb(0x8F8C85), separator: rgb(0xEAE8E1, 0.10),
                keyStroke: rgb(0xEAE8E1, 0.10), keyStrokeWidth: 0.5,
                keyCornerRadius: 2,
                calloutFill: rgb(0x24221F),
                candidateHighlightFill: rgb(0x1D1C19)
            )
        case (.aluminum, false):
            return ClickTypeTheme(
                id: id, isDark: false,
                backgroundColor: rgb(0xD4D5D2),
                keyFill: rgb(0xDEDFDC), keyPressedFill: rgb(0xC8C9C6), keyText: rgb(0x111214),
                functionKeyFill: rgb(0xD9DAD7), functionKeyPressedFill: rgb(0xC8C9C6), functionKeyText: rgb(0x111214),
                accent: rgb(0xA5563C),
                secondaryText: rgb(0x5E6062), separator: rgb(0x111214, 0.12),
                keyStroke: rgb(0x111214, 0.12), keyStrokeWidth: 0.5,
                keyCornerRadius: 6,
                calloutFill: rgb(0xE8E9E6),
                candidateHighlightFill: rgb(0xDEDFDC)
            )
        case (.aluminum, true):
            return ClickTypeTheme(
                id: id, isDark: true,
                backgroundColor: rgb(0x2B2C2E),
                keyFill: rgb(0x333437), keyPressedFill: rgb(0x3F4043), keyText: rgb(0xEAEAE6),
                functionKeyFill: rgb(0x2F3032), functionKeyPressedFill: rgb(0x3F4043), functionKeyText: rgb(0xEAEAE6),
                accent: rgb(0xC77A60),
                secondaryText: rgb(0x9A9C9F), separator: rgb(0xEAEAE6, 0.10),
                keyStroke: rgb(0xEAEAE6, 0.10), keyStrokeWidth: 0.5,
                keyCornerRadius: 6,
                calloutFill: rgb(0x44464A),
                candidateHighlightFill: rgb(0x333437)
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
// 宋黑混排：
//   键位标签、拼音串、辅助小字 —— 无衬线（SF Pro / 苹方），小字号清楚
//   候选词、标题、品牌字标 —— 思源宋体（随应用打包的子集，文件名 ClickTypeSerifSC-Medium.otf）
public extension ClickTypeTheme {
    /// 键位标签的基准字重：炭 Regular、纸 Light、铝 Medium
    private var labelWeight: UIFont.Weight {
        switch id {
        case .carbon: return .regular
        case .paper: return .light
        case .aluminum: return .medium
        }
    }

    /// SF Symbols 线条粗细，只用 light 或 regular
    var symbolWeight: UIImage.SymbolWeight {
        id == .paper ? .light : .regular
    }

    /// 无衬线字体，用于键位与功能性小字。不指定字重时用本主题的基准字重
    func font(ofSize size: CGFloat, weight: UIFont.Weight? = nil) -> UIFont {
        let resolved = weight ?? labelWeight
        let cacheKey = "sans|\(size)|\(resolved.rawValue)"
        if let cached = ClickTypeFontCache.fonts[cacheKey] { return cached }
        let font = UIFont.systemFont(ofSize: size, weight: resolved)
        ClickTypeFontCache.fonts[cacheKey] = font
        return font
    }

    /// 思源宋体，用于候选词与标题
    func serifFont(ofSize size: CGFloat) -> UIFont {
        ClickTypeSerif.font(ofSize: size)
    }

    func symbolConfiguration(pointSize: CGFloat) -> UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(pointSize: pointSize, weight: symbolWeight)
    }
}

/// 随应用打包的思源宋体子集（通用规范汉字 8105 字 + 词库用字 + 拉丁字母与标点）。
/// 按字体许可证的要求，子集改了名字，不再叫 Source Han Serif
public enum ClickTypeSerif {
    public static let postScriptName = "ClickTypeSerifSC-Medium"

    public static func font(ofSize size: CGFloat) -> UIFont {
        let cacheKey = "serif|\(size)"
        if let cached = ClickTypeFontCache.fonts[cacheKey] { return cached }
        let font: UIFont
        if let bundled = UIFont(name: postScriptName, size: size) {
            font = bundled
        } else {
            // 字体没装进包里时退回系统衬线体，汉字优先宋体
            var descriptor = UIFont.systemFont(ofSize: size, weight: .medium).fontDescriptor
            if let serif = descriptor.withDesign(.serif) { descriptor = serif }
            let songti = UIFontDescriptor(fontAttributes: [.family: "Songti SC"])
            descriptor = descriptor.addingAttributes([.cascadeList: [songti]])
            font = UIFont(descriptor: descriptor, size: size)
        }
        ClickTypeFontCache.fonts[cacheKey] = font
        return font
    }
}

/// 只在主线程（绘制与布局）读写
private enum ClickTypeFontCache {
    static var fonts: [String: UIFont] = [:]
}

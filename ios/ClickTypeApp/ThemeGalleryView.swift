import CoreText
import SwiftUI
import UIKit

/// 主题画廊：九套键盘主题的所见即所得预览 + 外观（跟随系统 / 浅色 / 深色）选择。
/// 预览与键盘扩展共用同一份 `ClickTypeTheme` 参数，颜色与圆角完全一致。
struct ThemeGalleryView: View {
    @Binding var appearance: String
    let showToast: (String) -> Void

    @State private var selected: ClickTypeThemeID = ClickTypePreferences.shared.themeID
    @State private var t9Enabled: Bool = ClickTypePreferences.shared.t9Enabled
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("中文键盘布局")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Picker("中文键盘布局", selection: $t9Enabled) {
                        Text("全键盘").tag(false)
                        Text("九键").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: t9Enabled) { newValue in
                        ClickTypePreferences.shared.t9Enabled = newValue
                        showToast(newValue ? "已切换为九键" : "已切换为全键盘")
                    }
                    Text("九键：左侧栏选拼音、1 键分词、长按数字键输入数字。键盘内长按「中/英」可随时切换布局。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("外观")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Picker("外观", selection: $appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("键盘主题")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    ForEach(ClickTypeThemeID.allCases) { themeID in
                        themeCard(themeID)
                    }
                }

                Text("也可以在键盘候选栏左侧轻点调色盘图标，随时循环切换主题。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
    }

    private func themeCard(_ themeID: ClickTypeThemeID) -> some View {
        let isSelected = (themeID == selected)
        let theme = ClickTypeTheme.resolve(id: themeID, dark: colorScheme == .dark)
        return Button {
            guard themeID != selected else { return }
            selected = themeID
            ClickTypePreferences.shared.themeID = themeID
            UISelectionFeedbackGenerator().selectionChanged()
            showToast("已切换为「\(themeID.displayName)」主题")
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                KeyboardThemePreview(theme: theme)
                    .frame(height: 148)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(themeID.displayName)
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text(themeID.tagline)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundColor(isSelected ? .accentColor : Color(UIColor.tertiaryLabel))
                }
            }
            .padding(12)
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(themeID.displayName)主题")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 迷你键盘预览：候选行 + 三行字母 + 底行，按比例缩小绘制
private struct KeyboardThemePreview: View {
    let theme: ClickTypeTheme

    private let row1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let row2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let row3 = ["z", "x", "c", "v", "b", "n", "m"]

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 4
            let side: CGFloat = 4
            let keyW = (geo.size.width - side * 2 - gap * 9) / 10
            let barH: CGFloat = 26
            let rowGap: CGFloat = 6
            let keyH = max(10, (geo.size.height - barH - 6 - rowGap * 3 - 4) / 4)
            let radius = min(theme.keyCornerRadius * 0.7, keyH / 2)

            ZStack(alignment: .top) {
                LinearGradient(
                    colors: [Color(theme.backgroundTop), Color(theme.backgroundBottom)],
                    startPoint: UnitPoint(x: 0.1, y: 0),
                    endPoint: UnitPoint(x: 0.9, y: 1)
                )

                VStack(spacing: 0) {
                    // 候选行
                    HStack(spacing: 10) {
                        Text("你好")
                            .font(themeFont(13, .medium))
                            .foregroundColor(Color(theme.keyText))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(theme.candidateHighlightFill))
                            )
                        ForEach(["拟好", "你", "尼"], id: \.self) { word in
                            Text(word)
                                .font(themeFont(13))
                                .foregroundColor(Color(theme.keyText))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: symbolWeight))
                            .foregroundColor(Color(theme.secondaryText))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: barH)

                    VStack(spacing: rowGap) {
                        HStack(spacing: gap) {
                            ForEach(row1, id: \.self) { letter in
                                keyCap(letter, width: keyW, height: keyH, radius: radius)
                            }
                        }
                        HStack(spacing: gap) {
                            ForEach(row2, id: \.self) { letter in
                                keyCap(letter, width: keyW, height: keyH, radius: radius)
                            }
                        }
                        HStack(spacing: gap) {
                            functionCap(systemImage: "shift", width: keyW * 1.3, height: keyH, radius: radius)
                            Spacer(minLength: 0)
                            ForEach(row3, id: \.self) { letter in
                                keyCap(letter, width: keyW, height: keyH, radius: radius)
                            }
                            Spacer(minLength: 0)
                            functionCap(systemImage: "delete.left", width: keyW * 1.3, height: keyH, radius: radius)
                        }
                        HStack(spacing: gap) {
                            functionCap(text: "123", width: keyW * 1.25, height: keyH, radius: radius)
                            functionCap(text: "中/英", width: keyW * 1.25, height: keyH, radius: radius)
                            keyCap("，", width: keyW, height: keyH, radius: radius)
                            capShape(fill: theme.keyFill, radius: radius, stroked: true)
                                .frame(height: keyH)
                                .overlay(
                                    Text("空格")
                                        .font(themeFont(9))
                                        .foregroundColor(Color(theme.secondaryText))
                                )
                            keyCap("。", width: keyW, height: keyH, radius: radius)
                            capShape(fill: theme.accentFill, radius: radius, stroked: false)
                                .frame(width: keyW * 2.2, height: keyH)
                                .overlay(
                                    Text("发送")
                                        .font(themeFont(9, .semibold))
                                        .foregroundColor(Color(theme.accentText))
                                )
                        }
                    }
                    .padding(.horizontal, side)
                    .padding(.top, 4)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// 与键盘扩展同一套字体：苹方
    private func themeFont(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> Font {
        Font(theme.font(ofSize: size, weight: weight) as CTFont)
    }

    private var symbolWeight: Font.Weight {
        switch theme.id {
        case .classic: return .regular
        case .ink: return .light
        case .aurora: return .medium
        case .carbon, .aluminum, .blush, .butter, .mint: return .regular
        case .paper: return .light
        }
    }

    private func capShape(fill: UIColor, radius: CGFloat, stroked: Bool) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(fill))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color(theme.keyStroke), lineWidth: stroked ? theme.keyStrokeWidth : 0)
            )
            .shadow(color: Color(theme.keyShadow), radius: theme.keyShadowBlur / 2, x: 0, y: 0.6)
    }

    private func keyCap(_ label: String, width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        capShape(fill: theme.keyFill, radius: radius, stroked: true)
            .frame(width: width, height: height)
            .overlay(
                Text(label)
                    .font(themeFont(12))
                    .foregroundColor(Color(theme.keyText))
            )
    }

    private func functionCap(text: String, width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        capShape(fill: theme.functionKeyFill, radius: radius, stroked: true)
            .frame(width: width, height: height)
            .overlay(
                Text(text)
                    .font(themeFont(8, .medium))
                    .foregroundColor(Color(theme.functionKeyText))
            )
    }

    private func functionCap(systemImage: String, width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        capShape(fill: theme.functionKeyFill, radius: radius, stroked: true)
            .frame(width: width, height: height)
            .overlay(
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: symbolWeight))
                    .foregroundColor(Color(theme.functionKeyText))
            )
    }
}

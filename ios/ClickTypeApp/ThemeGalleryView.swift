import CoreText
import SwiftUI
import UIKit

/// 键盘页：布局、外观（跟随系统 / 浅色 / 深色）与三种饰面的所见即所得预览。
/// 预览与键盘扩展共用同一份 `ClickTypeTheme` 参数，颜色与圆角完全一致。
struct ThemeGalleryView: View {
    @Binding var appearance: String
    let showToast: (String) -> Void

    @State private var selected: ClickTypeThemeID = ClickTypePreferences.shared.themeID
    @State private var t9Enabled: Bool = ClickTypePreferences.shared.t9Enabled
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("中文键盘布局")
                    TextTabs(
                        options: [false, true],
                        title: { $0 ? "九键" : "全键盘" },
                        selection: $t9Enabled
                    )
                    .onChange(of: t9Enabled) { newValue in
                        ClickTypePreferences.shared.t9Enabled = newValue
                        showToast(newValue ? "已切换为九键" : "已切换为全键盘")
                    }
                    Text("九键：左侧栏选拼音、1 键分词、长按数字键输入数字。键盘内长按「中/英」可随时切换布局。")
                        .font(.system(size: 12))
                        .foregroundColor(AppStyle.secondary)
                        .lineSpacing(3)
                }
                .padding(.vertical, 18)

                Hairline()

                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("外观")
                    TextTabs(
                        options: ["system", "light", "dark"],
                        title: { ["system": "跟随系统", "light": "浅色", "dark": "深色"][$0] ?? $0 },
                        selection: $appearance
                    )
                }
                .padding(.vertical, 18)

                Hairline()

                SectionLabel("键盘饰面")
                    .padding(.top, 18)

                ForEach(ClickTypeThemeID.allCases) { themeID in
                    themeRow(themeID)
                    Hairline()
                }

                Text("也可以在键盘候选栏左侧轻点调色盘图标，随时循环切换。")
                    .font(.system(size: 12))
                    .foregroundColor(AppStyle.secondary)
                    .padding(.vertical, 18)
            }
            .padding(.horizontal, 20)
        }
    }

    private func themeRow(_ themeID: ClickTypeThemeID) -> some View {
        let isSelected = (themeID == selected)
        let theme = ClickTypeTheme.resolve(id: themeID, dark: colorScheme == .dark)
        return Button {
            guard themeID != selected else { return }
            selected = themeID
            ClickTypePreferences.shared.themeID = themeID
            UISelectionFeedbackGenerator().selectionChanged()
            showToast("已切换为「\(themeID.displayName)」")
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(themeID.displayName)
                        .font(AppStyle.serif(20))
                        .foregroundColor(AppStyle.text)
                    Text(themeID.tagline)
                        .font(.system(size: 12))
                        .foregroundColor(AppStyle.secondary)
                    Spacer(minLength: 8)
                    Text(isSelected ? "当前" : "")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AppStyle.accent)
                }

                KeyboardThemePreview(theme: theme)
                    .frame(height: 148)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isSelected ? AppStyle.accent : AppStyle.hairline, lineWidth: isSelected ? 1 : 0.5)
                    )
            }
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(themeID.displayName)饰面")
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
                Color(theme.backgroundColor)

                VStack(spacing: 0) {
                    // 候选行
                    HStack(spacing: 10) {
                        Text("你好")
                            .font(serifFont(14))
                            .foregroundColor(Color(theme.keyText))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Color(theme.candidateHighlightFill))
                            )
                        ForEach(["拟好", "你", "尼"], id: \.self) { word in
                            Text(word)
                                .font(serifFont(14))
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
                            capShape(fill: theme.functionKeyFill, radius: radius, stroked: true)
                                .frame(width: keyW * 2.2, height: keyH)
                                .overlay(
                                    Text("发送")
                                        .font(themeFont(9))
                                        .foregroundColor(Color(theme.accent))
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

    /// 与键盘扩展同一套字体：键位用无衬线，候选词用思源宋体
    private func themeFont(_ size: CGFloat, _ weight: UIFont.Weight? = nil) -> Font {
        Font(theme.font(ofSize: size, weight: weight) as CTFont)
    }

    private func serifFont(_ size: CGFloat) -> Font {
        Font(theme.serifFont(ofSize: size) as CTFont)
    }

    private var symbolWeight: Font.Weight {
        theme.id == .paper ? .light : .regular
    }

    private func capShape(fill: UIColor, radius: CGFloat, stroked: Bool) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(fill))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color(theme.keyStroke), lineWidth: stroked ? theme.keyStrokeWidth : 0)
            )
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

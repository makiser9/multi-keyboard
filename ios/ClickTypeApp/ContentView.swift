import CoreText
import SwiftUI
import UIKit

// MARK: - 主应用的视觉参数
//
// 与键盘「炭」主题同一套中性色：层级只靠 0.5pt 细线、留白和 3%–5% 的明度差；
// 全应用只有一个低饱和强调色，只用在当前选中项和唯一的主操作上。
enum AppStyle {
    static let background = dynamic(0xE9E9E6, 0x111214)
    static let surface = dynamic(0xF4F4F1, 0x1A1C1F)
    static let text = dynamic(0x1A1C1F, 0xEAEAE6)
    static let secondary = dynamic(0x6E7074, 0x8B8D91)
    static let hairline = dynamic(0x1A1C1F, 0xEAEAE6, lightAlpha: 0.10, darkAlpha: 0.08)
    static let accent = dynamic(0x9A6F42, 0xB8895A)

    /// 思源宋体：只用于标题、词条和品牌字标
    static func serif(_ size: CGFloat) -> Font {
        Font(ClickTypeSerif.font(ofSize: size) as CTFont)
    }

    private static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? uiColor(dark, darkAlpha) : uiColor(light, lightAlpha)
        })
    }

    private static func uiColor(_ hex: UInt32, _ alpha: CGFloat) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

/// 0.5pt 分割线
struct Hairline: View {
    var body: some View {
        Rectangle().fill(AppStyle.hairline).frame(height: 0.5)
    }
}

/// 小节标签：无衬线小字
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .kerning(0.4)
            .foregroundColor(AppStyle.secondary)
    }
}

/// 文字选项条：当前项下方一道 1pt 强调色细线，其余项是次级文字。每项点按高度 44pt
struct TextTabs<Value: Hashable>: View {
    let options: [Value]
    let title: (Value) -> String
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 22) {
            ForEach(options, id: \.self) { option in
                let isSelected = (option == selection)
                Button {
                    selection = option
                } label: {
                    VStack(spacing: 5) {
                        Text(title(option))
                            .font(.system(size: 15, weight: isSelected ? .medium : .regular))
                            .foregroundColor(isSelected ? AppStyle.text : AppStyle.secondary)
                        Rectangle()
                            .fill(isSelected ? AppStyle.accent : Color.clear)
                            .frame(height: 1)
                    }
                    .fixedSize()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}

/// 细线框文字按钮。`prominent` 只给一屏里唯一的主操作用
struct LineButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(prominent ? AppStyle.accent : AppStyle.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(AppStyle.hairline, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// 扁平开关：细线轨道，开启时轨道填强调色。整行可点，行高 44pt
struct FlatToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 12)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(configuration.isOn ? AppStyle.accent : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(AppStyle.hairline, lineWidth: 0.5)
                        )
                        .frame(width: 36, height: 20)
                    Circle()
                        .fill(configuration.isOn ? AppStyle.background : AppStyle.secondary)
                        .frame(width: 14, height: 14)
                        .padding(.horizontal, 3)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "开" : "关")
    }
}

struct ContentView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    @State private var selectedTab: Int = 0 // 0: 打字体验, 1: 键盘, 2: 隐私
    /// 外观模式："system" | "light" | "dark"，与键盘扩展共享
    @State private var appearance: String = ClickTypePreferences.shared.themeMode
    @State private var toastMessage: String?

    private var preferredScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppStyle.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶栏品牌：与桌面图标同一个标志，字标用思源宋体
                HStack(alignment: .center, spacing: 10) {
                    Image("BrandMark")
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityHidden(true)

                    Text("ClickType")
                        .font(AppStyle.serif(20))
                        .foregroundColor(AppStyle.text)

                    Spacer()

                    Text("纯离线中文输入法")
                        .font(.system(size: 11))
                        .foregroundColor(AppStyle.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 6)

                TextTabs(
                    options: [0, 1, 2],
                    title: { ["打字体验", "键盘", "隐私"][$0] },
                    selection: $selectedTab
                )
                .padding(.horizontal, 20)

                Hairline()

                switch selectedTab {
                case 0:
                    TypingSandboxView(engine: engine, showToast: triggerToast)
                case 1:
                    ThemeGalleryView(appearance: $appearance, showToast: triggerToast)
                default:
                    PrivacyDashboardView(engine: engine, showToast: triggerToast)
                }
            }

            if let msg = toastMessage {
                Text(msg)
                    .font(.system(size: 13))
                    .foregroundColor(AppStyle.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(AppStyle.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(AppStyle.hairline, lineWidth: 0.5)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(.top, 58)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(preferredScheme)
        .onChange(of: appearance) { newValue in
            ClickTypePreferences.shared.themeMode = newValue
        }
    }

    private func triggerToast(_ msg: String) {
        withAnimation { toastMessage = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if toastMessage == msg {
                withAnimation { toastMessage = nil }
            }
        }
    }
}

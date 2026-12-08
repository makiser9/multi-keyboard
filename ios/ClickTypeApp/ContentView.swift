import SwiftUI

struct ContentView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    @State private var selectedTab: Int = 0 // 0: 打字体验, 1: 主题, 2: 隐私面板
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
            Color(UIColor.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶栏品牌
                HStack(spacing: 10) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(UIColor.systemBackground))
                        .frame(width: 32, height: 32)
                        .background(Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("ClickType")
                            .font(.headline)
                        Text("纯离线中文输入法")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 12)

                Picker("页面", selection: $selectedTab) {
                    Text("打字体验").tag(0)
                    Text("键盘").tag(1)
                    Text("隐私面板").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 18)
                .padding(.bottom, 10)

                Divider()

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
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(.regularMaterial)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
                    .padding(.top, 56)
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

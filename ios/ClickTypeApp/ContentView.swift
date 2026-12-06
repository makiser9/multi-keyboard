import SwiftUI

struct ContentView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    @State private var selectedTab: Int = 0 // 0: 打字体验, 1: 隐私面板
    @State private var isDarkTheme: Bool = false
    @State private var toastMessage: String?

    var body: some View {
        ZStack(alignment: .top) {
            (isDarkTheme ? Color(red: 0x09/255, green: 0x09/255, blue: 0x0B/255)
                         : Color(red: 0xF4/255, green: 0xF4/255, blue: 0xF5/255))
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶栏品牌与「素白 / 墨黑」主题切换（严格复刻 HTML 原型）
                HStack {
                    HStack(spacing: 8) {
                        Text("CT")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(isDarkTheme ? Color(white: 0.12) : .white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.gray.opacity(0.35), lineWidth: 1)
                            )
                            .cornerRadius(6)

                        VStack(alignment: .leading, spacing: 1) {
                            Text("ClickType")
                                .font(.system(size: 13, weight: .semibold))
                            Text("v1.0 · PURE OFFLINE ENGINE")
                                .font(.system(size: 10, weight: .regular, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }

                    Spacer()

                    HStack(spacing: 2) {
                        Button("素白") {
                            isDarkTheme = false
                            ClickTypePreferences.shared.themeMode = "light"
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(!isDarkTheme ? Color.primary : Color.clear)
                        .foregroundColor(!isDarkTheme ? Color(UIColor.systemBackground) : .secondary)
                        .cornerRadius(6)

                        Button("墨黑") {
                            isDarkTheme = true
                            ClickTypePreferences.shared.themeMode = "dark"
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isDarkTheme ? Color.primary : Color.clear)
                        .foregroundColor(isDarkTheme ? Color(UIColor.systemBackground) : .secondary)
                        .cornerRadius(6)
                    }
                    .padding(2)
                    .background(Color.secondary.opacity(0.12))
                    .cornerRadius(8)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)

                // 分段控制器：「打字体验」 / 「隐私面板」
                HStack(spacing: 4) {
                    tabButton(title: "打字体验", index: 0)
                    tabButton(title: "隐私面板", index: 1)
                }
                .padding(4)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(12)
                .padding(.horizontal, 18)
                .padding(.bottom, 10)

                Divider()

                if selectedTab == 0 {
                    TypingSandboxView(engine: engine, showToast: triggerToast)
                } else {
                    PrivacyDashboardView(engine: engine, showToast: triggerToast)
                }
            }

            if let msg = toastMessage {
                Text(msg)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.primary)
                    .foregroundColor(Color(UIColor.systemBackground))
                    .clipShape(Capsule())
                    .shadow(radius: 6)
                    .padding(.top, 56)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(isDarkTheme ? .dark : .light)
    }

    private func tabButton(title: String, index: Int) -> some View {
        let active = (selectedTab == index)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedTab = index
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(active ? (isDarkTheme ? Color(white: 0.18) : .white) : Color.clear)
                .foregroundColor(active ? .primary : .secondary)
                .cornerRadius(8)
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

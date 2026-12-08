import SwiftUI
import UIKit

struct TypingSandboxView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    let showToast: (String) -> Void

    @State private var sandboxText: String = ""
    @FocusState private var editorFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 18) {
                Text("\(sandboxText.count) 字")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(AppStyle.secondary)

                Spacer()

                Button("清空") {
                    sandboxText = ""
                    engine.resetComposition()
                    showToast("已清空内容")
                }
                .buttonStyle(QuietTextButtonStyle())

                Button("复制") {
                    guard !sandboxText.isEmpty else {
                        showToast("暂无可复制的内容")
                        return
                    }
                    UIPasteboard.general.string = sandboxText
                    showToast("已复制到剪贴板")
                    if ClickTypePreferences.shared.autoClearClipboard {
                        let snap = sandboxText
                        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
                            if UIPasteboard.general.string == snap {
                                UIPasteboard.general.string = ""
                            }
                        }
                    }
                }
                .buttonStyle(QuietTextButtonStyle())
            }
            .padding(.horizontal, 20)

            Hairline()

            // 这一屏唯一的主角：输入区
            ZStack(alignment: .topLeading) {
                TextEditor(text: $sandboxText)
                    .focused($editorFocused)
                    .font(.system(size: 17))
                    .foregroundColor(AppStyle.text)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)

                if sandboxText.isEmpty {
                    Text("点这里，切到 ClickType 键盘开始打字。")
                        .font(.system(size: 17))
                        .foregroundColor(AppStyle.secondary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // 引擎候选预览：没切到系统键盘时，也能在这里验证解码结果
            if !engine.candidates.isEmpty {
                Hairline()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if !engine.segmentedPinyin.isEmpty {
                            Text(engine.segmentedPinyin)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(AppStyle.secondary)
                                .padding(.trailing, 10)
                        }
                        ForEach(engine.candidates.prefix(8)) { cand in
                            Button(cand.word) {
                                let committed = engine.selectCandidate(at: cand.id)
                                sandboxText += committed
                            }
                            .buttonStyle(.plain)
                            .font(AppStyle.serif(18))
                            .foregroundColor(cand.id == 0 ? AppStyle.text : AppStyle.secondary)
                            .padding(.horizontal, 10)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }

            Hairline()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    SectionLabel("试试")
                    ForEach(["nihao", "jintianwanshangchishenme", "xian", "nihso", "pengyou", "offline"], id: \.self) { demo in
                        Button(demo) {
                            engine.resetComposition()
                            for ch in demo {
                                engine.pushKey(ch)
                            }
                        }
                        .buttonStyle(QuietTextButtonStyle(monospaced: true))
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

/// 低对比度文字按钮：非核心操作用。点按高度 44pt
private struct QuietTextButtonStyle: ButtonStyle {
    var monospaced: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, design: monospaced ? .monospaced : .default))
            .foregroundColor(AppStyle.secondary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

import SwiftUI
import UIKit

struct TypingSandboxView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    let showToast: (String) -> Void

    @State private var sandboxText: String = ""
    @FocusState private var editorFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // 顶部极简离线状态栏
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                Text("纯本地运行 · 0 字节联网 · 双模态渐进式隐私")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(Color.secondary.opacity(0.06))

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(sandboxText.count) 字符")
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(.secondary)

                    Spacer()

                    Button("清空") {
                        sandboxText = ""
                        engine.resetComposition()
                        showToast("已清空内容")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.28), lineWidth: 1))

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
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.secondary.opacity(0.16))
                    .cornerRadius(6)
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $sandboxText)
                        .focused($editorFocused)
                        .font(.system(size: 16))
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)

                    if sandboxText.isEmpty {
                        Text("点击此处唤起「ClickType」系统键盘体验秒出词与免跳转纯离线语音…\n也可点击下方快捷拼音芯片直接验证端侧 C++17 mmap 引擎。")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary.opacity(0.65))
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

                // 引擎内联预览胶囊条（未切换到系统键盘时也可在宿主内一键验证 C++17 解码器）
                if !engine.candidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !engine.segmentedPinyin.isEmpty {
                                Text(engine.segmentedPinyin)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.primary)
                                    .foregroundColor(Color(UIColor.systemBackground))
                                    .cornerRadius(5)
                            }
                            ForEach(engine.candidates.prefix(8)) { cand in
                                Button(cand.word) {
                                    let committed = engine.selectCandidate(at: cand.id)
                                    sandboxText += committed
                                }
                                .font(.system(size: 14, weight: cand.id == 0 ? .medium : .regular))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(cand.id == 0 ? 0.18 : 0.08))
                                .cornerRadius(6)
                            }
                        }
                    }
                }

                // 快捷词演示芯片
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("试试:")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        ForEach(["sujian", "jintianwanshangchishenme", "xian", "nihso", "zongwen", "offline"], id: \.self) { demo in
                            Button(demo) {
                                engine.resetComposition()
                                for ch in demo {
                                    engine.pushKey(ch)
                                }
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.28), lineWidth: 1))
                        }
                    }
                }
            }
            .padding(18)
        }
    }
}

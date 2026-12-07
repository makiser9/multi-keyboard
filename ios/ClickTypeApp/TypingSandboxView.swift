import SwiftUI
import UIKit

struct TypingSandboxView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    let showToast: (String) -> Void

    @State private var sandboxText: String = ""
    @State private var selectedMode: ClickTypeKeyboardMode = ClickTypePreferences.shared.keyboardMode
    @FocusState private var editorFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // 1. 默认键盘布局一键切换条（同步 App Group 供系统键盘扩展即刻生效）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("默认键盘:")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)

                    ForEach(ClickTypeKeyboardMode.allCases) { mode in
                        let active = (selectedMode == mode)
                        Button(mode.displayName) {
                            selectedMode = mode
                            ClickTypePreferences.shared.keyboardMode = mode
                            engine.setKeyboardMode(mode)
                            showToast("已切换为 \(mode.displayName)")
                        }
                        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(active ? Color.primary : Color.secondary.opacity(0.10))
                        .foregroundColor(active ? Color(UIColor.systemBackground) : .primary)
                        .cornerRadius(7)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
            }
            .background(Color.secondary.opacity(0.05))

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("\(sandboxText.count) 字符 · \(selectedMode.shortBadge)")
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(.secondary)

                    Spacer()

                    if editorFocused {
                        Button("收起键盘") {
                            editorFocused = false
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary)
                        .foregroundColor(Color(UIColor.systemBackground))
                        .cornerRadius(6)
                    }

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
                        ClickTypePreferences.shared.recordClipboardItem(sandboxText)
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
                        Text("点击此处唤起「ClickType」系统键盘：\n• 左上角 CT 打开 2×4 菜单切换九宫格 / 26 键 / 手写 / 笔画 / 五笔 / 双拼 / 日韩欧\n• 顶栏「文/A」开启边写边译，「AI+」智能润色，长按空格或点语音转文字免跳转录音")
                            .font(.system(size: 13.5))
                            .lineSpacing(3)
                            .foregroundColor(.secondary.opacity(0.7))
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .padding(8)
                .background(Color(UIColor.secondarySystemGroupedBackground))
                .cornerRadius(12)

                // 引擎内联预览胶囊条
                if !engine.candidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !engine.displayPreedit.isEmpty {
                                Text(engine.displayPreedit)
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
                                .font(.system(size: 14, weight: cand.id == 0 ? .semibold : .regular))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(cand.id == 0 ? 0.18 : 0.08))
                                .cornerRadius(6)
                            }
                        }
                    }
                }

                // 快捷词演示芯片（含九宫格动态重切分 9349467487832 与 26 键整句解码验证）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("引擎快测:")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)

                        Button("T9: 9349467487832") {
                            engine.setKeyboardMode(.t9Pinyin)
                            engine.resetComposition()
                            for ch in "9349467487832" { engine.pushKey(ch) }
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.32), lineWidth: 1))

                        ForEach(["juanjishenjingwangluo", "jjsjwl", "hecigongzhen", "zichanfuzhaibiao", "jintianwanshangchishenme", "nihso", "offline"], id: \.self) { demo in
                            Button(demo) {
                                engine.setKeyboardMode(.qwerty26)
                                engine.resetComposition()
                                for ch in demo { engine.pushKey(ch) }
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
            .padding(16)
        }
        .onAppear {
            selectedMode = ClickTypePreferences.shared.keyboardMode
        }
    }
}

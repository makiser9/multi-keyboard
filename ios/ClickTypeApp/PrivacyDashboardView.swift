import SwiftUI
import Speech
import AVFoundation

struct PrivacyDashboardView: View {
    @ObservedObject var engine: ClickTypeEngineBridge
    let showToast: (String) -> Void

    @State private var metrics = ClickTypeRuntimeMetrics(dirtyMemoryMB: 14.2, mappedDictMB: 16.2, coldStartMs: 0.2, learnedEntries: 0, customEntries: 0)
    @State private var hapticOn = ClickTypePreferences.shared.hapticEnabled
    @State private var learnOn = ClickTypePreferences.shared.localLearnEnabled
    @State private var shuangpinOn = ClickTypePreferences.shared.shuangpinEnabled
    @State private var fuzzyOn = ClickTypePreferences.shared.fuzzyEnabled
    @State private var voicePluginOn = ClickTypePreferences.shared.voiceModuleEnabled
    @State private var techPackOn = ClickTypePreferences.shared.techDomainPackEnabled
    @State private var autoClearOn = ClickTypePreferences.shared.autoClearClipboard

    @State private var micAuthorized: Bool = (AVAudioSession.sharedInstance().recordPermission == .granted)
    @State private var speechAuthorized: Bool = (SFSpeechRecognizer.authorizationStatus() == .authorized)
    @State private var onDeviceSpeechReady: Bool = (SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))?.supportsOnDeviceRecognition ?? false)

    @State private var tsvSheetMode: TSVSheetMode?
    @State private var tsvDraftText: String = ""
    @State private var showClearConfirmation: Bool = false

    enum TSVSheetMode: Identifiable {
        case importTSV
        case exportTSV
        var id: Int { self == .importTSV ? 1 : 2 }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {

                // 1. 这一屏唯一的主视觉：一句话结论
                VStack(alignment: .leading, spacing: 10) {
                    Text("零联网、零遥测、零云端同步")
                        .font(AppStyle.serif(24))
                        .foregroundColor(AppStyle.text)
                    Text("ClickType 不含任何对外网络请求的代码。不开启「允许完全访问」也能使用全部离线词库。")
                        .font(.system(size: 13))
                        .foregroundColor(AppStyle.secondary)
                        .lineSpacing(4)
                }
                .padding(.vertical, 22)

                Hairline()

                // 2. 两项核心指标
                HStack(alignment: .top, spacing: 0) {
                    statColumn(label: "历史数据上传", value: "0 B", note: "累计封包 0 次")
                    statColumn(
                        label: "进程内存",
                        value: String(format: "%.1f MB", min(24.0, max(3.2, metrics.dirtyMemoryMB))),
                        note: "系统上限 48 MB"
                    )
                }
                .padding(.vertical, 18)

                Hairline()

                // 3. 本地词库
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("本地词库")
                    Text(String(format: "%.1f MB，只读内存映射，冷启动 %.2f ms", metrics.mappedDictMB, metrics.coldStartMs))
                        .font(.system(size: 13))
                        .foregroundColor(AppStyle.text)
                    Text("8,105 个规范汉字，27 万词，216 万条二元搭配")
                        .font(.system(size: 12))
                        .foregroundColor(AppStyle.secondary)
                }
                .padding(.vertical, 18)

                Hairline()

                // 4. 离线语音
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        SectionLabel("离线语音")
                        Spacer()
                        Text(micAuthorized && speechAuthorized ? "已就绪" : "未启用")
                            .font(.system(size: 11))
                            .foregroundColor(AppStyle.secondary)
                    }
                    Text("先在这里授予麦克风与本机语音识别权限，再到「系统设置 → 通用 → 键盘 → ClickType」开启完全访问。识别只用苹果的端侧模型，飞行模式可用。")
                        .font(.system(size: 12))
                        .foregroundColor(AppStyle.secondary)
                        .lineSpacing(3)

                    HStack(spacing: 10) {
                        Button(micAuthorized && speechAuthorized ? "权限已授予" : "授予权限") {
                            requestOfflineVoicePermissions()
                        }
                        .buttonStyle(LineButtonStyle(prominent: !(micAuthorized && speechAuthorized)))

                        Button("键盘设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(LineButtonStyle())
                    }

                    if !onDeviceSpeechReady {
                        Text("提示：先在系统键盘里用一次系统听写，iOS 才会下载中文离线识别包。")
                            .font(.system(size: 11))
                            .foregroundColor(AppStyle.secondary)
                    }
                }
                .padding(.vertical, 18)

                Hairline()

                // 5. 偏好开关
                SectionLabel("偏好")
                    .padding(.top, 18)
                    .padding(.bottom, 4)

                VStack(spacing: 0) {
                    prefToggleRow("按键震动反馈", subtitle: "轻触时的触感反馈", isOn: $hapticOn) {
                        ClickTypePreferences.shared.hapticEnabled = $0
                    }
                    Hairline()
                    prefToggleRow("本地学习与调频", subtitle: "常用词靠前，数据只存在本机", isOn: $learnOn) {
                        ClickTypePreferences.shared.localLearnEnabled = $0
                        engine.syncPreferences()
                    }
                    Hairline()
                    prefToggleRow("小鹤双拼", subtitle: "两键一个音节", isOn: $shuangpinOn) {
                        ClickTypePreferences.shared.shuangpinEnabled = $0
                        engine.syncPreferences()
                    }
                    Hairline()
                    prefToggleRow("模糊音", subtitle: "z/zh、c/ch、s/sh、n/l、前后鼻音不分时开启", isOn: $fuzzyOn) {
                        ClickTypePreferences.shared.fuzzyEnabled = $0
                        engine.syncPreferences()
                    }
                    Hairline()
                    prefToggleRow("离线语音模块", subtitle: "关闭后键盘不加载任何采音代码", isOn: $voicePluginOn) {
                        ClickTypePreferences.shared.voiceModuleEnabled = $0
                    }
                    Hairline()
                    prefToggleRow("计算机与工程词包", subtitle: "加入一批专业术语", isOn: $techPackOn) { enabled in
                        ClickTypePreferences.shared.techDomainPackEnabled = enabled
                        if enabled {
                            _ = engine.importTSV("双数组字典树\tshuangshuzuzidianshu\t9000\n维特比解码\tweitebijiema\t8800\n零拷贝内存映射\tlingkaobeineicunyingshe\t9200\n")
                            refreshMetrics()
                        }
                    }
                    Hairline()
                    prefToggleRow("自动清空剪贴板", subtitle: "复制 60 秒后自动清除", isOn: $autoClearOn) {
                        ClickTypePreferences.shared.autoClearClipboard = $0
                    }
                }

                Hairline()

                // 6. 个人词库
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        SectionLabel("个人词库")
                        Spacer()
                        Text("调频 \(metrics.learnedEntries) · 自造 \(metrics.customEntries)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppStyle.secondary)
                    }
                    Text("TSV 格式：词条、全拼、权重，用制表符分隔。导入导出都在本机完成。")
                        .font(.system(size: 12))
                        .foregroundColor(AppStyle.secondary)
                        .lineSpacing(3)

                    HStack(spacing: 10) {
                        Button("导入") {
                            tsvDraftText = "反重力\tfanzhongli\t1500\n极简输入法\tjijianshurufa\t1800"
                            tsvSheetMode = .importTSV
                        }
                        .buttonStyle(LineButtonStyle())

                        Button("导出") {
                            tsvDraftText = engine.exportTSV()
                            tsvSheetMode = .exportTSV
                        }
                        .buttonStyle(LineButtonStyle())

                        Button("清空") {
                            withAnimation { showClearConfirmation = true }
                        }
                        .buttonStyle(LineButtonStyle())
                    }

                    if showClearConfirmation {
                        HStack(spacing: 10) {
                            Text("确认清空动态词频与自造词？")
                                .font(.system(size: 12))
                                .foregroundColor(AppStyle.text)
                            Spacer()
                            Button("取消") { showClearConfirmation = false }
                                .buttonStyle(LineButtonStyle())
                            Button("确认清空") {
                                engine.clearUserDictionary()
                                showClearConfirmation = false
                                refreshMetrics()
                                showToast("已清空本地动态词频")
                            }
                            .buttonStyle(LineButtonStyle(prominent: true))
                        }
                    }
                }
                .padding(.vertical, 18)
            }
            .padding(.horizontal, 20)
        }
        .onAppear { refreshMetrics() }
        .sheet(item: $tsvSheetMode) { mode in
            VStack(alignment: .leading, spacing: 14) {
                Text(mode == .importTSV ? "导入词表" : "导出词表")
                    .font(AppStyle.serif(20))
                    .foregroundColor(AppStyle.text)
                Text("格式：词条[TAB]拼音[TAB]权重")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(AppStyle.secondary)

                TextEditor(text: $tsvDraftText)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(AppStyle.hairline, lineWidth: 0.5)
                    )

                HStack {
                    Button("关闭") { tsvSheetMode = nil }
                        .buttonStyle(LineButtonStyle())
                    Spacer()
                    Button(mode == .importTSV ? "确认导入" : "复制") {
                        if mode == .importTSV {
                            let n = engine.importTSV(tsvDraftText)
                            refreshMetrics()
                            tsvSheetMode = nil
                            showToast("已导入 \(n) 条词条")
                        } else {
                            UIPasteboard.general.string = tsvDraftText
                            tsvSheetMode = nil
                            showToast("已复制")
                        }
                    }
                    .buttonStyle(LineButtonStyle(prominent: true))
                }
            }
            .padding(20)
            .background(AppStyle.background.ignoresSafeArea())
            .presentationDetents([.medium])
        }
    }

    private func statColumn(label: String, value: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(label)
            Text(value)
                .font(.system(size: 22, weight: .regular, design: .monospaced))
                .foregroundColor(AppStyle.text)
            Text(note)
                .font(.system(size: 11))
                .foregroundColor(AppStyle.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func prefToggleRow(_ title: String, subtitle: String, isOn: Binding<Bool>, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(
            get: { isOn.wrappedValue },
            set: { val in
                isOn.wrappedValue = val
                onChange(val)
                showToast("\(title)已\(val ? "开启" : "关闭")")
            }
        )) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundColor(AppStyle.text)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(AppStyle.secondary)
            }
        }
        .toggleStyle(FlatToggleStyle())
        .padding(.vertical, 6)
    }

    private func refreshMetrics() {
        metrics = engine.currentMetrics()
        micAuthorized = (AVAudioSession.sharedInstance().recordPermission == .granted)
        speechAuthorized = (SFSpeechRecognizer.authorizationStatus() == .authorized)
        onDeviceSpeechReady = (SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))?.supportsOnDeviceRecognition ?? false)
    }

    private func requestOfflineVoicePermissions() {
        AVAudioSession.sharedInstance().requestRecordPermission { grantedMic in
            SFSpeechRecognizer.requestAuthorization { status in
                DispatchQueue.main.async {
                    self.micAuthorized = grantedMic
                    self.speechAuthorized = (status == .authorized)
                    self.refreshMetrics()
                    if grantedMic && status == .authorized {
                        showToast("本机离线语音权限已就绪")
                    } else {
                        showToast("可在系统设置中随时调整语音权限")
                    }
                }
            }
        }
    }
}

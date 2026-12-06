import UIKit

/// ClickType — 系统键盘扩展主控制器（UIInputViewController）
/// - 默认未开启「允许完全访问」时：100% 本地 mmap 四层词库、整句解码、二维高斯触点容错、小鹤双拼与动态调频立即可用；
/// - 按需开启「允许完全访问」时：激活免跳转 `OfflineWebAudioDictationController` 纯端侧离线听写，全程 0 字节联网；
/// - 生命周期保证：`viewWillDisappear` 与内存告警时强制调用 `stopDictation()`，确保收起键盘立即熄灭系统橙色麦克风指示灯。
@MainActor
public final class KeyboardViewController: UIInputViewController {

    private let engine = ClickTypeEngineBridge()
    private let dictation = OfflineWebAudioDictationController(localeIdentifier: "zh-CN")

    private let candidateBar = CandidateBarAndWaveView()
    private let canvasView = ClickTypeCanvasView()
    private var heightConstraint: NSLayoutConstraint?

    private var isListeningVoice: Bool = false

    public override func viewDidLoad() {
        super.viewDidLoad()
        setupLayout()
        setupEngine()
        setupDictationBridge()
        syncAppearanceAndReturnKey()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        engine.syncPreferences()
        canvasView.isShuangpin = ClickTypePreferences.shared.shuangpinEnabled
        dictation.isModuleEnabled = ClickTypePreferences.shared.voiceModuleEnabled
        if dictation.isModuleEnabled && hasFullAccess {
            dictation.attachIfNeeded(to: view)
        }
        syncAppearanceAndReturnKey()
        refreshCandidatesUI()
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 红线保证：键盘收起瞬间强制释放 WebKit 麦克风轨道与端侧 Speech 会话，立即熄灭橙色指示点
        dictation.stopDictation()
        isListeningVoice = false
    }

    public override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // 若逼近 iOS 扩展内存水位，主动卸载可选语音桥接器，死守 < 25MB Dirty RAM 红线
        if ClickTypeEngineBridge.currentProcessDirtyMemoryMB() > 22.0 {
            dictation.teardownWebBridge()
            isListeningVoice = false
        }
    }

    public override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncAppearanceAndReturnKey()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        syncAppearanceAndReturnKey()
    }

    // MARK: - Setup
    private func setupLayout() {
        // 固定总高 244pt（候选栏 44pt + 4 行键位 196pt + 底部留白 4pt），任何面板切换高度零跳变
        let hc = view.heightAnchor.constraint(equalToConstant: 244)
        hc.priority = UILayoutPriority(999)
        hc.isActive = true
        self.heightConstraint = hc

        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(candidateBar)
        view.addSubview(canvasView)

        NSLayoutConstraint.activate([
            candidateBar.topAnchor.constraint(equalTo: view.topAnchor),
            candidateBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            candidateBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            candidateBar.heightAnchor.constraint(equalToConstant: 44),

            canvasView.topAnchor.constraint(equalTo: candidateBar.bottomAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        candidateBar.onSelectCandidate = { [weak self] idx in
            self?.commitCandidate(at: idx)
        }
        candidateBar.onToggleDrawer = { [weak self] expanded in
            guard let self else { return }
            self.canvasView.showCandidateDrawer(expanded, candidates: self.engine.candidates)
            self.candidateBar.updateCandidates(self.engine.candidates, segmentedPinyin: self.engine.segmentedPinyin, drawerExpanded: expanded)
        }
        candidateBar.onTapVoiceButton = { [weak self] in
            self?.toggleOfflineDictation()
        }

        canvasView.onSelectGridCandidate = { [weak self] idx in
            self?.commitCandidate(at: idx)
        }
        canvasView.onCloseDrawer = { [weak self] in
            guard let self else { return }
            self.canvasView.showCandidateDrawer(false, candidates: [])
            self.candidateBar.updateCandidates(self.engine.candidates, segmentedPinyin: self.engine.segmentedPinyin, drawerExpanded: false)
        }
        canvasView.onKeyAction = { [weak self] action in
            self?.handleKeyAction(action)
        }
    }

    private func setupEngine() {
        let prefs = ClickTypePreferences.shared
        let dictPath = prefs.bundledPKDictPath()
        let walPath = prefs.userWalFileURL(hasFullAccess: hasFullAccess).path
        engine.mountDictionary(pkdictPath: dictPath, walPath: walPath)
        canvasView.isShuangpin = prefs.shuangpinEnabled
    }

    private func setupDictationBridge() {
        dictation.isModuleEnabled = ClickTypePreferences.shared.voiceModuleEnabled
        if dictation.isModuleEnabled && hasFullAccess {
            dictation.attachIfNeeded(to: view)
        }

        dictation.onStateChange = { [weak self] st in
            guard let self else { return }
            switch st {
            case .starting, .listening:
                self.isListeningVoice = true
            case .idle, .unavailable:
                self.isListeningVoice = false
            }
            self.candidateBar.updateDictationState(st)
        }

        // LCP 差分流式写入光标：完美支持离线语音自动加标点（如回改补入逗号与问号）
        dictation.onTranscriptDiff = { [weak self] deleteCount, insertedText in
            guard let self else { return }
            for _ in 0..<deleteCount {
                self.textDocumentProxy.deleteBackward()
            }
            if !insertedText.isEmpty {
                self.textDocumentProxy.insertText(insertedText)
            }
        }
    }

    // MARK: - Actions
    private func toggleOfflineDictation() {
        if isListeningVoice {
            dictation.stopDictation()
            isListeningVoice = false
        } else {
            // 先挂载 1x1 透明采音桥再启动纯端侧离线听写
            if hasFullAccess {
                dictation.attachIfNeeded(to: view)
            }
            dictation.startDictation(hasFullAccess: hasFullAccess)
        }
    }

    private func commitCandidate(at index: Int) {
        let word = engine.selectCandidate(at: index)
        if !word.isEmpty {
            textDocumentProxy.insertText(word)
        }
        let stillHasComposition = !engine.rawPinyin.isEmpty
        if !stillHasComposition {
            canvasView.showCandidateDrawer(false, candidates: [])
        } else if candidateBar.isDrawerExpanded {
            canvasView.showCandidateDrawer(true, candidates: engine.candidates)
        }
        refreshCandidatesUI()
    }

    private func flushPendingCompositionAsFirstCandidate() {
        while !engine.rawPinyin.isEmpty {
            if !engine.candidates.isEmpty {
                let w = engine.selectCandidate(at: 0)
                if !w.isEmpty { textDocumentProxy.insertText(w) }
            } else {
                textDocumentProxy.insertText(engine.rawPinyin)
                engine.resetComposition()
            }
        }
    }

    private func handleKeyAction(_ action: ClickTypeCanvasView.KeyAction) {
        if isListeningVoice {
            dictation.stopDictation()
            isListeningVoice = false
        }

        switch action {
        case .letter(let ch, let nx, let ny, let kw, let kh):
            if canvasView.isEnglish {
                let out = canvasView.isShift ? String(ch).uppercased() : String(ch)
                textDocumentProxy.insertText(out)
                if canvasView.isShift {
                    canvasView.isShift = false
                }
            } else {
                syncContextFromProxy()
                engine.pushKey(ch, normX: nx, normY: ny, keyW: kw, keyH: kh)
                refreshCandidatesUI()
            }

        case .symbol(let sym, let autoReturnAlpha):
            flushPendingCompositionAsFirstCandidate()
            textDocumentProxy.insertText(sym)
            engine.setContext("")
            if autoReturnAlpha {
                canvasView.setLayerMode(.alpha)
            }
            refreshCandidatesUI()

        case .shift:
            if canvasView.isEnglish {
                canvasView.isShift.toggle()
            } else {
                toggleEnglishMode()
            }

        case .backspace:
            if !engine.backspace() {
                textDocumentProxy.deleteBackward()
                syncContextFromProxy()
            }
            refreshCandidatesUI()

        case .toggle123:
            if case .alpha = canvasView.layerMode {
                canvasView.setLayerMode(.numbers(moreSymbols: false))
            } else {
                canvasView.setLayerMode(.alpha)
            }

        case .secondaryMode:
            switch canvasView.layerMode {
            case .alpha:
                toggleEnglishMode()
            case .numbers:
                canvasView.setLayerMode(.emoji)
            case .emoji:
                canvasView.setLayerMode(.numbers(moreSymbols: false))
            }

        case .toggleMoreSymbols:
            if case .numbers(let more) = canvasView.layerMode {
                canvasView.setLayerMode(.numbers(moreSymbols: !more))
            }

        case .space:
            if !canvasView.isEnglish && !engine.rawPinyin.isEmpty {
                commitCandidate(at: 0)
            } else {
                textDocumentProxy.insertText(" ")
                engine.setContext("")
                refreshCandidatesUI()
            }

        case .moveCursor(let offset):
            if engine.rawPinyin.isEmpty {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
                syncContextFromProxy()
            }

        case .returnKey:
            if !engine.rawPinyin.isEmpty {
                let raw = engine.rawPinyin.replacingOccurrences(of: "'", with: "")
                textDocumentProxy.insertText(raw)
                engine.resetComposition()
                refreshCandidatesUI()
            } else {
                textDocumentProxy.insertText("\n")
                engine.setContext("")
                refreshCandidatesUI()
            }
        }
    }

    private func toggleEnglishMode() {
        if !engine.rawPinyin.isEmpty {
            textDocumentProxy.insertText(engine.rawPinyin.replacingOccurrences(of: "'", with: ""))
            engine.resetComposition()
        }
        canvasView.isEnglish.toggle()
        canvasView.isShift = false
        refreshCandidatesUI()
    }

    private func syncContextFromProxy() {
        guard let before = textDocumentProxy.documentContextBeforeInput, !before.isEmpty else {
            engine.setContext("")
            return
        }
        let suffix = String(before.suffix(2))
        if suffix.count == 2 {
            engine.setContext(String(suffix.suffix(1)))
        } else {
            engine.setContext(suffix)
        }
    }

    private func refreshCandidatesUI() {
        let drawerOpen = candidateBar.isDrawerExpanded && !engine.candidates.isEmpty
        candidateBar.updateCandidates(engine.candidates, segmentedPinyin: engine.segmentedPinyin, drawerExpanded: drawerOpen)
    }

    private func syncAppearanceAndReturnKey() {
        let prefMode = ClickTypePreferences.shared.themeMode
        let isDark: Bool = {
            if prefMode == "dark" { return true }
            if prefMode == "light" { return false }
            return traitCollection.userInterfaceStyle == .dark || textDocumentProxy.keyboardAppearance == .dark
        }()

        view.backgroundColor = ClickTypePalette.keyboardBackground(dark: isDark)
        candidateBar.applyTheme(dark: isDark)
        canvasView.applyTheme(dark: isDark)

        // 根据宿主输入框 returnKeyType 动态切换按钮文案
        switch textDocumentProxy.returnKeyType {
        case .send: canvasView.returnKeyTitle = "发送"
        case .search, .google, .yahoo: canvasView.returnKeyTitle = "搜索"
        case .go, .route: canvasView.returnKeyTitle = "前往"
        case .done: canvasView.returnKeyTitle = "完成"
        case .next: canvasView.returnKeyTitle = "下一项"
        default: canvasView.returnKeyTitle = "换行"
        }
    }
}

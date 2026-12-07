import UIKit

/// ClickType — 系统键盘扩展主控制器（UIInputViewController）
/// - 完整复刻微信输入法核心交互、四态顶部工具栏、九宫格动态重切分、26 键上标下滑、手写/笔画/五笔/双拼/日韩欧多语种、8x5 表情与边写边译；
/// - 配色保持 ClickType 素白 / 墨黑极简无彩色 Zinc 设计语言；
/// - 修复 iOS 26 键盘视图压扁与 WKWebView 免跳转端侧语音采集全部问题。
@MainActor
public final class KeyboardViewController: UIInputViewController {

    private let engine = ClickTypeEngineBridge()
    private let dictation = OfflineWebAudioDictationController(localeIdentifier: "zh-CN")

    // Self-sizing root container preventing iOS 18/26 UIInputView autoresizing compression
    private let rootContainer = UIView()
    private var rootHeightConstraint: NSLayoutConstraint?

    private let translationOverlay = LiveTranslationOverlayView()
    private var translationHeightConstraint: NSLayoutConstraint?

    private let candidateBar = CandidateBarAndWaveView()
    private var candidateBarHeightConstraint: NSLayoutConstraint?
    private let canvasView = ClickTypeCanvasView()
    private let fullCoverPanels = FullCoverPanelsView()

    // Ergonomic adaptive height constants (pt): generous 48pt keys in portrait, compact 36pt keys in landscape
    private var currentBaseKeyboardHeight: CGFloat {
        traitCollection.verticalSizeClass == .compact ? 208 : 270
    }
    private var currentCandidateBarHeight: CGFloat {
        traitCollection.verticalSizeClass == .compact ? 36 : 42
    }
    private let translationBarHeight: CGFloat = 52

    // Auxiliary buffers for non-Pinyin modes (Stroke, Wubi, Japanese, Korean, European, Handwriting)
    private var auxRawBuffer: String = ""
    private var koreanJamoBuffer: [String] = []
    private var auxCandidates: [ClickTypeCandidate] = []
    private var displayedCandidates: [ClickTypeCandidate] = []

    // Inline host marked text & bidirectional live translation tracking
    private var hasActiveMarkedText: Bool = false
    private var isLiveTranslationOpen: Bool = false
    private var translationSourceBuffer: String = ""
    private var injectedTranslationCharCount: Int = 0
    private var assocRevertTimer: Timer?
    private var lastShiftTapTime: TimeInterval = 0
    private var lastCommittedQuery: String = ""

    private var isListeningVoice: Bool = false
    private var isVoiceMemoMode: Bool = false

    public override func viewDidLoad() {
        super.viewDidLoad()
        inputView?.allowsSelfSizing = true
        view.clipsToBounds = false

        setupLayout()
        setupEngine()
        setupDictationBridge()
        updateAdaptiveHeightMetrics()
        syncAppearanceAndReturnKey()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let prefs = ClickTypePreferences.shared
        ClickTypeHaptics.shared.prepareAll()
        canvasView.keyboardMode = prefs.keyboardMode
        canvasView.needsGlobeKey = needsInputModeSwitchKey
        fullCoverPanels.allowPasteboardRead = hasFullAccess
        engine.syncPreferences()
        candidateBar.rebuildIdleToolbarButtons()

        dictation.isModuleEnabled = prefs.voiceModuleEnabled
        if dictation.isModuleEnabled && hasFullAccess {
            dictation.attachIfNeeded(to: rootContainer)
        }
        updateAdaptiveHeightMetrics()
        syncAppearanceAndReturnKey()
        refreshCandidatesUI()
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ClickTypeHaptics.shared.prepareAll()
        canvasView.needsGlobeKey = needsInputModeSwitchKey
        canvasView.setNeedsLayout()
        canvasView.setNeedsDisplay()
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        assocRevertTimer?.invalidate()
        clearHostMarkedPreedit()
        // 红线保证：键盘收起瞬间强制释放 WebKit 麦克风轨道与端侧 Speech 会话，立即熄灭橙色指示点
        dictation.stopDictation()
        isListeningVoice = false
    }

    public override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        if ClickTypeEngineBridge.currentProcessDirtyMemoryMB() > 24.0 {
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
        updateAdaptiveHeightMetrics()
        syncAppearanceAndReturnKey()
    }

    private func updateAdaptiveHeightMetrics() {
        let baseH = currentBaseKeyboardHeight
        candidateBarHeightConstraint?.constant = currentCandidateBarHeight
        rootHeightConstraint?.constant = isLiveTranslationOpen ? (baseH + translationBarHeight) : baseH
    }

    // MARK: - Bulletproof AutoLayout Hierarchy
    private func setupLayout() {
        rootContainer.translatesAutoresizingMaskIntoConstraints = false
        rootContainer.clipsToBounds = false
        view.addSubview(rootContainer)

        let hc = rootContainer.heightAnchor.constraint(equalToConstant: currentBaseKeyboardHeight)
        hc.priority = UILayoutPriority(999)
        self.rootHeightConstraint = hc

        translationOverlay.translatesAutoresizingMaskIntoConstraints = false
        translationOverlay.isHidden = true
        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        fullCoverPanels.translatesAutoresizingMaskIntoConstraints = false

        rootContainer.addSubview(translationOverlay)
        rootContainer.addSubview(candidateBar)
        rootContainer.addSubview(canvasView)
        rootContainer.addSubview(fullCoverPanels)

        canvasView.externalBubbleHost = rootContainer

        let trH = translationOverlay.heightAnchor.constraint(equalToConstant: 0)
        self.translationHeightConstraint = trH
        let cbH = candidateBar.heightAnchor.constraint(equalToConstant: currentCandidateBarHeight)
        self.candidateBarHeightConstraint = cbH

        NSLayoutConstraint.activate([
            rootContainer.topAnchor.constraint(equalTo: view.topAnchor),
            rootContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rootContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rootContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hc,

            translationOverlay.topAnchor.constraint(equalTo: rootContainer.topAnchor),
            translationOverlay.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            translationOverlay.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            trH,

            candidateBar.topAnchor.constraint(equalTo: translationOverlay.bottomAnchor),
            candidateBar.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            candidateBar.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            cbH,

            canvasView.topAnchor.constraint(equalTo: candidateBar.bottomAnchor),
            canvasView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor),

            fullCoverPanels.topAnchor.constraint(equalTo: candidateBar.topAnchor),
            fullCoverPanels.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            fullCoverPanels.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            fullCoverPanels.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor)
        ])

        wireCallbacks()
    }

    private func wireCallbacks() {
        // 1. Live Translation Overlay
        translationOverlay.onCycleLanguagePair = { [weak self] in
            guard let self else { return }
            let next = ClickTypeOfflineTranslator.nextPair(after: ClickTypePreferences.shared.liveTranslatePair)
            ClickTypePreferences.shared.liveTranslatePair = next
            self.applyLiveTranslationToHost()
        }
        translationOverlay.onClearSource = { [weak self] in
            guard let self else { return }
            self.resetAllCompositions()
            self.translationSourceBuffer = ""
            self.applyLiveTranslationToHost()
        }
        translationOverlay.onClose = { [weak self] in
            self?.setLiveTranslationOpen(false)
        }

        // 2. Top Dynamic Bar
        candidateBar.onToolbarAction = { [weak self] act in
            self?.handleToolbarAction(act)
        }
        candidateBar.onSelectCandidate = { [weak self] idx, cand in
            self?.commitDisplayedCandidate(at: idx, candidate: cand)
        }
        candidateBar.onSelectAssociation = { [weak self] word in
            guard let self else { return }
            self.assocRevertTimer?.invalidate()
            self.insertCommittedText(word, triggerAssociations: false)
            self.candidateBar.showIdleToolbar()
        }
        candidateBar.onTapSemanticAICapsule = { [weak self] query in
            guard let self else { return }
            self.assocRevertTimer?.invalidate()
            self.candidateBar.showAIPromptBanner(query: query)
        }
        candidateBar.onSelectAIResponse = { [weak self] response in
            guard let self else { return }
            self.insertCommittedText(response, triggerAssociations: false)
            self.candidateBar.showIdleToolbar()
        }
        candidateBar.onDismissBannerOrAssociations = { [weak self] in
            guard let self else { return }
            self.assocRevertTimer?.invalidate()
            self.candidateBar.showIdleToolbar()
        }
        candidateBar.onToggleDrawer = { [weak self] expanded in
            guard let self else { return }
            self.canvasView.showCandidateDrawer(expanded, candidates: self.displayedCandidates)
            self.candidateBar.updateCandidates(self.displayedCandidates, drawerExpanded: expanded)
        }
        candidateBar.onTapVoiceButton = { [weak self] in
            self?.toggleOfflineDictation(memoMode: false)
        }

        // 3. Canvas View
        canvasView.onSelectGridCandidate = { [weak self] idx, cand in
            self?.commitDisplayedCandidate(at: idx, candidate: cand)
        }
        canvasView.onCloseDrawer = { [weak self] in
            guard let self else { return }
            self.canvasView.showCandidateDrawer(false, candidates: [])
            self.candidateBar.updateCandidates(self.displayedCandidates, drawerExpanded: false)
        }
        canvasView.onSelectT9Syllable = { [weak self] idx in
            guard let self else { return }
            _ = self.engine.selectT9Syllable(at: idx)
            self.refreshCandidatesUI()
        }
        canvasView.onHandwritingStrokesChanged = { [weak self] strokes in
            guard let self else { return }
            if strokes.isEmpty {
                self.auxCandidates = []
            } else {
                self.auxCandidates = ClickTypeHandwritingRecognizer.recognize(
                    strokes: strokes,
                    showPinyinAnnotation: self.canvasView.handwritingLookupMode
                )
            }
            self.refreshCandidatesUI()
        }
        canvasView.onKeyAction = { [weak self] action in
            self?.handleKeyAction(action)
        }

        // 4. Full Cover Panels (1-frame hard cut)
        fullCoverPanels.onCloseToKeyboard = { [weak self] in
            self?.candidateBar.isMainMenuOpen = false
        }
        fullCoverPanels.onInsertText = { [weak self] txt in
            guard let self else { return }
            self.resetAllCompositions()
            self.insertCommittedText(txt, triggerAssociations: false)
        }
        fullCoverPanels.onBackspace = { [weak self] in
            self?.performBackspace()
        }
        fullCoverPanels.onSelectKeyboardMode = { [weak self] mode, lookupMode in
            guard let self else { return }
            self.switchKeyboardMode(to: mode, handwritingLookup: lookupMode)
        }
        fullCoverPanels.onToggleVoiceRecording = { [weak self] in
            guard let self else { return }
            let memo = (self.fullCoverPanels.activePanel == .voiceRecorder(memoMode: true))
            self.toggleOfflineDictation(memoMode: memo)
        }
        fullCoverPanels.onSetVoiceLocale = { [weak self] loc in
            self?.dictation.setLocale(loc)
        }
        fullCoverPanels.onToolbarConfigChanged = { [weak self] in
            self?.candidateBar.rebuildIdleToolbarButtons()
        }
        fullCoverPanels.onThemeToggled = { [weak self] in
            self?.syncAppearanceAndReturnKey()
        }
        fullCoverPanels.onEnginePrefsChanged = { [weak self] in
            self?.engine.syncPreferences()
            self?.refreshCandidatesUI()
        }
    }

    private func setupEngine() {
        let prefs = ClickTypePreferences.shared
        let dictPath = prefs.bundledPKDictPath()
        let walPath = prefs.userWalFileURL(hasFullAccess: hasFullAccess).path
        engine.mountDictionary(pkdictPath: dictPath, walPath: walPath)
        canvasView.keyboardMode = prefs.keyboardMode
    }

    private func setupDictationBridge() {
        dictation.isModuleEnabled = ClickTypePreferences.shared.voiceModuleEnabled
        if dictation.isModuleEnabled && hasFullAccess {
            dictation.attachIfNeeded(to: rootContainer)
        }

        dictation.onStateChange = { [weak self] st in
            guard let self else { return }
            switch st {
            case .starting:
                self.isListeningVoice = true
                self.fullCoverPanels.updateVoiceRecorderUI(isListening: true, status: "正在拉起端侧麦克风…")
            case .listening(let rms):
                self.isListeningVoice = true
                self.fullCoverPanels.updateVoiceRecorderUI(isListening: true, status: "正在聆听 · 实时上屏中", rms: rms)
            case .idle:
                self.isListeningVoice = false
                self.fullCoverPanels.updateVoiceRecorderUI(isListening: false, status: "录音已完成，轻点可继续说话")
            case .unavailable(let reason):
                self.isListeningVoice = false
                self.fullCoverPanels.updateVoiceRecorderUI(isListening: false, status: reason)
            }
            self.candidateBar.updateDictationState(st)
        }

        dictation.onTranscriptDiff = { [weak self] deleteCount, insertedText in
            guard let self else { return }
            self.clearHostMarkedPreedit()
            for _ in 0..<deleteCount {
                self.textDocumentProxy.deleteBackward()
            }
            if !insertedText.isEmpty {
                self.textDocumentProxy.insertText(insertedText)
            }
        }

        dictation.onFullTranscriptUpdate = { [weak self] fullText, isFinal in
            guard let self else { return }
            self.fullCoverPanels.updateVoiceRecorderUI(
                isListening: self.isListeningVoice,
                status: isFinal ? "识别完成" : "正在聆听 · 实时上屏中",
                transcript: fullText
            )
            if isFinal && self.isVoiceMemoMode && !fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let df = DateFormatter()
                df.dateFormat = "HH:mm"
                let entry = "[\(df.string(from: Date()))] \(fullText)"
                var memos = ClickTypePreferences.shared.voiceMemos
                memos.insert(entry, at: 0)
                ClickTypePreferences.shared.voiceMemos = memos
            }
        }
    }

    // MARK: - Top Toolbar & Mode Switching
    private func handleToolbarAction(_ action: CandidateBarAndWaveView.ToolbarAction) {
        assocRevertTimer?.invalidate()
        switch action {
        case .mainMenu:
            let opening = (fullCoverPanels.activePanel != .mainMenu)
            candidateBar.isMainMenuOpen = opening
            fullCoverPanels.showPanel(opening ? .mainMenu : .none)
        case .aiAsk:
            fullCoverPanels.showPanel(.none)
            candidateBar.isMainMenuOpen = false
            let contextSeed = lastCommittedQuery.isEmpty
                ? String((textDocumentProxy.documentContextBeforeInput ?? "").suffix(16)).trimmingCharacters(in: .whitespacesAndNewlines)
                : lastCommittedQuery
            candidateBar.showAIPromptBanner(query: contextSeed)
        case .liveTranslate:
            fullCoverPanels.showPanel(.none)
            candidateBar.isMainMenuOpen = false
            setLiveTranslationOpen(!isLiveTranslationOpen)
        case .clipboard:
            candidateBar.isMainMenuOpen = false
            fullCoverPanels.showPanel(.clipboard)
        case .emoji:
            candidateBar.isMainMenuOpen = false
            fullCoverPanels.showPanel(.emoji)
        case .voice:
            toggleOfflineDictation(memoMode: false)
        case .collapseKeyboard:
            dismissKeyboard()
        }
    }

    private func setLiveTranslationOpen(_ open: Bool) {
        resetAllCompositions()
        isLiveTranslationOpen = open
        candidateBar.isLiveTranslateActive = open
        translationSourceBuffer = ""
        injectedTranslationCharCount = 0

        translationOverlay.isHidden = !open
        translationHeightConstraint?.constant = open ? translationBarHeight : 0
        updateAdaptiveHeightMetrics()
        updateTranslationOverlayUI()
        inputView?.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func switchKeyboardMode(to mode: ClickTypeKeyboardMode, handwritingLookup: Bool) {
        resetAllCompositions()
        ClickTypePreferences.shared.keyboardMode = mode
        canvasView.isEnglish = false
        canvasView.shiftState = .off
        canvasView.handwritingLookupMode = handwritingLookup
        canvasView.setLayerMode(.primary)
        canvasView.keyboardMode = mode
        engine.setKeyboardMode(mode)
        candidateBar.isMainMenuOpen = false
        refreshCandidatesUI()
    }

    // MARK: - Dictation Control
    private func toggleOfflineDictation(memoMode: Bool) {
        isVoiceMemoMode = memoMode
        if isListeningVoice {
            dictation.stopDictation()
            isListeningVoice = false
        } else {
            resetAllCompositions()
            if hasFullAccess {
                dictation.attachIfNeeded(to: rootContainer)
            }
            dictation.startDictation(hasFullAccess: hasFullAccess)
        }
    }

    // MARK: - Composition, Preedit & Candidate Selection
    private var usesCppPinyinEngine: Bool {
        guard !canvasView.isEnglish else { return false }
        let m = canvasView.keyboardMode
        return m == .t9Pinyin || m == .qwerty26 || m == .shuangpin
    }

    private var activePreeditString: String {
        if canvasView.isEnglish { return "" }
        switch canvasView.keyboardMode {
        case .t9Pinyin, .qwerty26, .shuangpin:
            return engine.rawPinyin.isEmpty ? "" : engine.displayPreedit
        case .wubi:
            return auxRawBuffer
        case .stroke:
            return auxRawBuffer
                .replacingOccurrences(of: "1", with: "㇐")
                .replacingOccurrences(of: "2", with: "㇑")
                .replacingOccurrences(of: "3", with: "㇒")
                .replacingOccurrences(of: "4", with: "㇔")
                .replacingOccurrences(of: "5", with: "㇕")
        case .japanese:
            return ClickTypeJapaneseDecoder.decode(auxRawBuffer).hiragana
        case .korean:
            return ClickTypeKoreanHangul.compose(koreanJamoBuffer)
        case .european:
            return auxRawBuffer
        case .handwriting:
            return ""
        }
    }

    private var hasActiveComposition: Bool {
        if !engine.rawPinyin.isEmpty { return true }
        if !auxRawBuffer.isEmpty { return true }
        if !koreanJamoBuffer.isEmpty { return true }
        if canvasView.keyboardMode == .handwriting && canvasView.hasHandwritingStrokes { return true }
        return false
    }

    private func syncHostMarkedPreedit(_ preedit: String) {
        if isLiveTranslationOpen || !ClickTypePreferences.shared.inlinePreeditEnabled {
            clearHostMarkedPreedit()
            updateTranslationOverlayUI()
            return
        }
        if !preedit.isEmpty {
            let len = (preedit as NSString).length
            textDocumentProxy.setMarkedText(preedit, selectedRange: NSRange(location: len, length: 0))
            hasActiveMarkedText = true
        } else if hasActiveMarkedText {
            clearHostMarkedPreedit()
        }
    }

    private func clearHostMarkedPreedit() {
        if hasActiveMarkedText {
            textDocumentProxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
            textDocumentProxy.unmarkText()
            hasActiveMarkedText = false
        }
    }

    private func resetAllCompositions() {
        engine.resetComposition()
        auxRawBuffer = ""
        koreanJamoBuffer.removeAll()
        auxCandidates.removeAll()
        canvasView.clearHandwritingStrokes(notify: false)
        canvasView.showCandidateDrawer(false, candidates: [])
        clearHostMarkedPreedit()
        updateTranslationOverlayUI()
    }

    private func commitDisplayedCandidate(at displayIdx: Int, candidate: ClickTypeCandidate) {
        assocRevertTimer?.invalidate()
        ClickTypeHaptics.shared.commitTap()

        // 1. Inline Emoji Candidate (id < 0) or Auxiliary Decoder Mode
        if candidate.id < 0 || !usesCppPinyinEngine {
            var word = candidate.word
            if canvasView.keyboardMode == .handwriting && canvasView.handwritingLookupMode,
               let paren = word.firstIndex(of: "(") {
                word = String(word[..<paren])
            }
            resetAllCompositions()
            insertCommittedText(word, triggerAssociations: true)
            refreshCandidatesUI(preservePostCommit: true)
            return
        }

        // 2. Native C++17 Pinyin / T9 / Shuangpin Candidate (supports Partial Commit!)
        let word = engine.selectCandidate(at: candidate.id)
        let stillComposing = !engine.rawPinyin.isEmpty
        if !stillComposing {
            clearHostMarkedPreedit()
            canvasView.showCandidateDrawer(false, candidates: [])
        }
        if !word.isEmpty {
            insertCommittedText(word, triggerAssociations: !stillComposing)
        }
        if stillComposing {
            if candidateBar.isDrawerExpanded {
                refreshCandidatesUI()
                canvasView.showCandidateDrawer(true, candidates: displayedCandidates)
            } else {
                refreshCandidatesUI()
            }
        } else {
            refreshCandidatesUI(preservePostCommit: true)
        }
    }

    private func insertCommittedText(_ word: String, triggerAssociations: Bool) {
        guard !word.isEmpty else { return }
        clearHostMarkedPreedit()

        if isLiveTranslationOpen {
            translationSourceBuffer += word
            applyLiveTranslationToHost()
            return
        }

        textDocumentProxy.insertText(word)
        lastCommittedQuery = word

        if triggerAssociations && !canvasView.isEnglish {
            engine.setContext(word)
            let preds = engine.candidates.filter { $0.isPrediction }
            let (items, aiQ) = ClickTypeEmojiCatalog.postCommitAssociations(for: word, enginePredictions: preds)
            // Engine predictions stay internal; clear raw candidates so canvas doesn't stay in composing state
            engine.resetComposition()
            candidateBar.showPostCommitAssociations(items: items, semanticAIQuery: aiQ)
            scheduleAssociationAutoRevert(hasAICapsule: aiQ != nil)
        }
    }

    private func scheduleAssociationAutoRevert(hasAICapsule: Bool) {
        assocRevertTimer?.invalidate()
        let timeout: TimeInterval = hasAICapsule ? 3.2 : 1.6
        assocRevertTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.candidateBar.barMode == .postCommitAssociations && !self.hasActiveComposition {
                    self.candidateBar.showIdleToolbar()
                }
            }
        }
    }

    private func updateTranslationOverlayUI() {
        guard isLiveTranslationOpen else { return }
        let pairLabel = ClickTypeOfflineTranslator.label(for: ClickTypePreferences.shared.liveTranslatePair)
        translationOverlay.updateContent(
            pairLabel: pairLabel,
            sourceText: translationSourceBuffer,
            preedit: activePreeditString
        )
    }

    private func applyLiveTranslationToHost() {
        updateTranslationOverlayUI()
        clearHostMarkedPreedit()
        for _ in 0..<injectedTranslationCharCount {
            textDocumentProxy.deleteBackward()
        }
        injectedTranslationCharCount = 0

        guard !translationSourceBuffer.isEmpty else { return }
        let translated = ClickTypeOfflineTranslator.translate(
            translationSourceBuffer,
            pair: ClickTypePreferences.shared.liveTranslatePair
        )
        if !translated.isEmpty {
            textDocumentProxy.insertText(translated)
            injectedTranslationCharCount = translated.count
        }
    }

    private func flushPendingCompositionOnPunctOrSwitch() {
        guard hasActiveComposition else { return }
        if usesCppPinyinEngine {
            while !engine.rawPinyin.isEmpty {
                if !engine.candidates.isEmpty {
                    let w = engine.selectCandidate(at: 0)
                    clearHostMarkedPreedit()
                    if !w.isEmpty { insertCommittedText(w, triggerAssociations: false) }
                } else {
                    let raw = engine.rawPinyin.replacingOccurrences(of: "'", with: "")
                    engine.resetComposition()
                    clearHostMarkedPreedit()
                    insertCommittedText(raw, triggerAssociations: false)
                }
            }
        } else if let first = displayedCandidates.first {
            var w = first.word
            if canvasView.keyboardMode == .handwriting && canvasView.handwritingLookupMode,
               let p = w.firstIndex(of: "(") {
                w = String(w[..<p])
            }
            resetAllCompositions()
            insertCommittedText(w, triggerAssociations: false)
        } else {
            let pre = activePreeditString
            resetAllCompositions()
            if !pre.isEmpty { insertCommittedText(pre, triggerAssociations: false) }
        }
    }

    // MARK: - Key Action Dispatch
    private func handleKeyAction(_ action: ClickTypeCanvasView.KeyAction) {
        assocRevertTimer?.invalidate()
        if isListeningVoice {
            dictation.stopDictation()
            isListeningVoice = false
        }

        switch action {
        case .letter(let ch, let nx, let ny, let kw, let kh):
            handleLetterInput(ch, normX: nx, normY: ny, keyW: kw, keyH: kh)

        case .t9Digit(let digit):
            if digit == "1" && engine.rawPinyin.isEmpty {
                // Idle T9 key `1 (@#)` opens categorized symbols or quick @#
                fullCoverPanels.showPanel(.symbols)
                return
            }
            if engine.rawPinyin.isEmpty {
                syncContextFromProxyBeforeNewComposition()
            }
            engine.pushKey(digit)
            refreshCandidatesUI()

        case .strokeKey(let sk):
            auxRawBuffer.append(sk)
            auxCandidates = ClickTypeStrokeDecoder.decode(auxRawBuffer)
            refreshCandidatesUI()

        case .symbol(let sym, let autoReturnPrimary):
            flushPendingCompositionOnPunctOrSwitch()
            insertCommittedText(sym, triggerAssociations: false)
            engine.setContext("")
            if autoReturnPrimary {
                canvasView.setLayerMode(.primary)
            }
            refreshCandidatesUI()

        case .shift:
            handleShiftTap()

        case .backspace:
            performBackspace()

        case .retype:
            resetAllCompositions()
            refreshCandidatesUI()

        case .toggle123:
            if case .primary = canvasView.layerMode {
                flushPendingCompositionOnPunctOrSwitch()
                canvasView.setLayerMode(.numbers(moreSymbols: false))
            } else {
                canvasView.setLayerMode(.primary)
            }
            refreshCandidatesUI()

        case .toggleMoreSymbols:
            if case .numbers(let more) = canvasView.layerMode {
                canvasView.setLayerMode(.numbers(moreSymbols: !more))
            }

        case .openEmojiPanel:
            flushPendingCompositionOnPunctOrSwitch()
            fullCoverPanels.showPanel(.emoji)

        case .openSymbolsPanel:
            flushPendingCompositionOnPunctOrSwitch()
            fullCoverPanels.showPanel(.symbols)

        case .openKeyboardSelector:
            flushPendingCompositionOnPunctOrSwitch()
            fullCoverPanels.showPanel(.keyboardSelector)

        case .toggleLanguage:
            toggleLanguageMode()

        case .nextSystemKeyboard:
            advanceToNextInputMode()

        case .space:
            if hasActiveComposition {
                if let first = displayedCandidates.first {
                    commitDisplayedCandidate(at: 0, candidate: first)
                } else {
                    flushPendingCompositionOnPunctOrSwitch()
                    refreshCandidatesUI()
                }
            } else {
                insertCommittedText(" ", triggerAssociations: false)
                engine.setContext("")
                candidateBar.showIdleToolbar()
            }

        case .longPressVoice:
            toggleOfflineDictation(memoMode: false)

        case .moveCursor(let offset):
            if !hasActiveComposition {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
            }

        case .returnKey:
            if hasActiveComposition {
                if canvasView.keyboardMode == .t9Pinyin || canvasView.keyboardMode == .stroke || canvasView.keyboardMode == .handwriting || canvasView.keyboardMode == .korean || canvasView.keyboardMode == .japanese {
                    // WeChat Spec: `确定` commits the top candidate (or Hangul/Kana preedit)
                    if let first = displayedCandidates.first {
                        commitDisplayedCandidate(at: 0, candidate: first)
                    } else {
                        flushPendingCompositionOnPunctOrSwitch()
                        refreshCandidatesUI()
                    }
                } else {
                    // 26-key Pinyin/Wubi: Return commits clean raw ASCII letters
                    let raw = usesCppPinyinEngine
                        ? engine.rawPinyin.replacingOccurrences(of: "'", with: "")
                        : auxRawBuffer
                    resetAllCompositions()
                    insertCommittedText(raw, triggerAssociations: false)
                    refreshCandidatesUI()
                }
            } else {
                insertCommittedText("\n", triggerAssociations: false)
                engine.setContext("")
                candidateBar.showIdleToolbar()
            }
        }
    }

    private func handleLetterInput(_ ch: Character, normX: Float, normY: Float, keyW: Float, keyH: Float) {
        let isShifted = (canvasView.shiftState != .off)

        // Direct English or One-Shot Uppercase Pass-Through
        if canvasView.isEnglish || (isShifted && [.qwerty26, .shuangpin, .wubi].contains(canvasView.keyboardMode)) {
            flushPendingCompositionOnPunctOrSwitch()
            let out = isShifted ? String(ch).uppercased() : String(ch)
            insertCommittedText(out, triggerAssociations: false)
            if canvasView.shiftState == .oneShot {
                canvasView.shiftState = .off
            }
            candidateBar.showIdleToolbar()
            return
        }

        switch canvasView.keyboardMode {
        case .qwerty26, .shuangpin, .t9Pinyin:
            if engine.rawPinyin.isEmpty {
                syncContextFromProxyBeforeNewComposition()
            }
            engine.pushKey(ch, normX: normX, normY: normY, keyW: keyW, keyH: keyH)
            refreshCandidatesUI()

        case .wubi:
            auxRawBuffer.append(ch)
            engine.pushKey(ch, normX: normX, normY: normY, keyW: keyW, keyH: keyH)
            auxCandidates = ClickTypeWubiDecoder.decode(auxRawBuffer, fallbackCandidates: engine.candidates)
            // Wubi 4-code auto-commit when unique match
            if auxRawBuffer.count == 4, let top = auxCandidates.first, auxCandidates.count == 1 {
                resetAllCompositions()
                insertCommittedText(top.word, triggerAssociations: true)
                refreshCandidatesUI(preservePostCommit: true)
            } else {
                refreshCandidatesUI()
            }

        case .japanese:
            auxRawBuffer.append(ch)
            auxCandidates = ClickTypeJapaneseDecoder.decode(auxRawBuffer).candidates
            refreshCandidatesUI()

        case .korean:
            if let jamo = ClickTypeKoreanHangul.jamo(for: ch, shifted: isShifted) {
                koreanJamoBuffer.append(jamo)
                if canvasView.shiftState == .oneShot {
                    canvasView.shiftState = .off
                }
                let composed = ClickTypeKoreanHangul.compose(koreanJamoBuffer)
                auxCandidates = composed.isEmpty ? [] : [
                    ClickTypeCandidate(id: 0, word: composed, rawKey: composed, consumedKeys: koreanJamoBuffer.count)
                ]
                refreshCandidatesUI()
            }

        case .european:
            let cStr = isShifted ? String(ch).uppercased() : String(ch)
            auxRawBuffer += cStr
            if canvasView.shiftState == .oneShot {
                canvasView.shiftState = .off
            }
            auxCandidates = ClickTypeEuropeanAccents.candidates(for: auxRawBuffer)
            refreshCandidatesUI()

        case .stroke, .handwriting:
            break
        }
    }

    private func handleShiftTap() {
        let now = ProcessInfo.processInfo.systemUptime
        let isDoubleTap = (now - lastShiftTapTime) < 0.34
        lastShiftTapTime = now

        switch canvasView.shiftState {
        case .off:
            canvasView.shiftState = .oneShot
        case .oneShot:
            canvasView.shiftState = isDoubleTap ? .capsLock : .off
        case .capsLock:
            canvasView.shiftState = .off
        }
    }

    private func toggleLanguageMode() {
        flushPendingCompositionOnPunctOrSwitch()
        canvasView.isEnglish.toggle()
        canvasView.shiftState = .off
        refreshCandidatesUI()
    }

    private func performBackspace() {
        if usesCppPinyinEngine && !engine.rawPinyin.isEmpty {
            _ = engine.backspace()
            refreshCandidatesUI()
            if candidateBar.isDrawerExpanded {
                if displayedCandidates.isEmpty {
                    canvasView.showCandidateDrawer(false, candidates: [])
                } else {
                    canvasView.showCandidateDrawer(true, candidates: displayedCandidates)
                }
            }
            return
        }

        if canvasView.keyboardMode == .wubi && !auxRawBuffer.isEmpty {
            auxRawBuffer.removeLast()
            _ = engine.backspace()
            auxCandidates = ClickTypeWubiDecoder.decode(auxRawBuffer, fallbackCandidates: engine.candidates)
            refreshCandidatesUI()
            return
        }

        if !auxRawBuffer.isEmpty {
            auxRawBuffer.removeLast()
            switch canvasView.keyboardMode {
            case .stroke:
                auxCandidates = ClickTypeStrokeDecoder.decode(auxRawBuffer)
            case .japanese:
                auxCandidates = ClickTypeJapaneseDecoder.decode(auxRawBuffer).candidates
            case .european:
                auxCandidates = ClickTypeEuropeanAccents.candidates(for: auxRawBuffer)
            default:
                auxCandidates = []
            }
            refreshCandidatesUI()
            return
        }

        if !koreanJamoBuffer.isEmpty {
            koreanJamoBuffer.removeLast()
            let composed = ClickTypeKoreanHangul.compose(koreanJamoBuffer)
            auxCandidates = composed.isEmpty ? [] : [
                ClickTypeCandidate(id: 0, word: composed, rawKey: composed, consumedKeys: koreanJamoBuffer.count)
            ]
            refreshCandidatesUI()
            return
        }

        if canvasView.keyboardMode == .handwriting && canvasView.hasHandwritingStrokes {
            canvasView.clearHandwritingStrokes(notify: true)
            return
        }

        if isLiveTranslationOpen && !translationSourceBuffer.isEmpty {
            translationSourceBuffer.removeLast()
            applyLiveTranslationToHost()
            return
        }

        clearHostMarkedPreedit()
        textDocumentProxy.deleteBackward()
        candidateBar.showIdleToolbar()
    }

    private func syncContextFromProxyBeforeNewComposition() {
        guard !isLiveTranslationOpen,
              let before = textDocumentProxy.documentContextBeforeInput,
              !before.isEmpty else {
            engine.setContext("")
            return
        }
        let suffix = String(before.suffix(6)).trimmingCharacters(in: .whitespacesAndNewlines)
        engine.setContext(suffix)
    }

    private func refreshCandidatesUI(preservePostCommit: Bool = false) {
        let composing = hasActiveComposition
        canvasView.isComposing = composing

        if usesCppPinyinEngine {
            canvasView.updateT9Syllables(engine.t9Syllables, selectedIndex: engine.selectedT9SyllableIndex)
        } else {
            canvasView.updateT9Syllables([], selectedIndex: 0)
        }

        if composing {
            let baseList: [ClickTypeCandidate]
            if usesCppPinyinEngine {
                let rawList = engine.candidates.filter { !$0.isPrediction }
                baseList = ClickTypeEmojiCatalog.injectInlineEmojis(
                    into: rawList,
                    segmentedPinyin: engine.segmentedPinyin,
                    rawPinyin: engine.rawPinyin
                )
            } else {
                baseList = auxCandidates
            }
            displayedCandidates = baseList
            syncHostMarkedPreedit(activePreeditString)
            updateTranslationOverlayUI()

            let drawerOpen = candidateBar.isDrawerExpanded && !displayedCandidates.isEmpty
            candidateBar.updateCandidates(displayedCandidates, drawerExpanded: drawerOpen)
            if !drawerOpen {
                canvasView.showCandidateDrawer(false, candidates: [])
            }
        } else {
            displayedCandidates = []
            clearHostMarkedPreedit()
            updateTranslationOverlayUI()
            canvasView.showCandidateDrawer(false, candidates: [])
            if !preservePostCommit && candidateBar.barMode == .composingCandidates {
                candidateBar.showIdleToolbar()
            }
        }
    }

    private func syncAppearanceAndReturnKey() {
        let prefMode = ClickTypePreferences.shared.themeMode
        let isDark: Bool = {
            if prefMode == "dark" { return true }
            if prefMode == "light" { return false }
            return traitCollection.userInterfaceStyle == .dark || textDocumentProxy.keyboardAppearance == .dark
        }()

        let bg = ClickTypePalette.keyboardBackground(dark: isDark)
        view.backgroundColor = bg
        rootContainer.backgroundColor = bg
        translationOverlay.applyTheme(dark: isDark)
        candidateBar.applyTheme(dark: isDark)
        canvasView.applyTheme(dark: isDark)
        fullCoverPanels.applyTheme(dark: isDark)

        switch textDocumentProxy.returnKeyType {
        case .send:
            canvasView.returnIconKind = .send
        case .search, .google, .yahoo:
            canvasView.returnIconKind = .search
        case .go, .route, .next:
            canvasView.returnIconKind = .go
        case .done:
            canvasView.returnIconKind = .done
        default:
            canvasView.returnIconKind = .returnArrow
        }
    }
}

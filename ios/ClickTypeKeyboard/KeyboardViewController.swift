import UIKit

/// 让系统在按键时播放标准键盘点击音（遵循用户「键盘点按音」系统设置）
extension UIInputView: UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}

/// 键盘底板：承载主题背景（纯色或自上而下渐变）。必须不透明，否则透明区域收不到触摸
final class KeyboardBackdropView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    func apply(theme: ClickTypeTheme) {
        guard let gradient = layer as? CAGradientLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = [theme.backgroundTop.cgColor, theme.backgroundBottom.cgColor]
        gradient.startPoint = CGPoint(x: 0.1, y: 0)
        gradient.endPoint = CGPoint(x: 0.9, y: 1)
        CATransaction.commit()
    }
}

/// ClickType — 系统键盘扩展主控制器（UIInputViewController）
/// - 默认未开启「允许完全访问」时：100% 本地 mmap 四层词库、整句解码、二维高斯触点容错、小鹤双拼与动态调频立即可用；
/// - 按需开启「允许完全访问」时：激活免跳转 `OfflineWebAudioDictationController` 纯端侧离线听写，全程 0 字节联网；
/// - 生命周期保证：`viewWillDisappear` 与内存告警时强制调用 `stopDictation()`，确保收起键盘立即熄灭系统橙色麦克风指示灯。
@MainActor
public final class KeyboardViewController: UIInputViewController {

    private let engine = ClickTypeEngineBridge()
    private let dictation = OfflineWebAudioDictationController(localeIdentifier: "zh-CN")

    private let backdrop = KeyboardBackdropView()
    private let candidateBar = CandidateBarAndWaveView()
    private let canvasView = ClickTypeCanvasView()
    private var heightConstraint: NSLayoutConstraint?
    private var barHeightConstraint: NSLayoutConstraint?

    private var isListeningVoice: Bool = false
    private var isDrawerOpen: Bool = false
    /// 词库是否成功挂载；失败时退化为直接输入字母，保证键盘始终可用
    private var engineReady: Bool = false
    /// 最近一次由本键盘上屏的词，用于判断宿主文本是否被外部改动
    private var lastCommittedTail: String = ""
    private var lastShiftTapAt: TimeInterval = 0
    /// 因输入框类型（网址 / 邮箱等）而自动切到英文时置位，离开该输入框后恢复中文
    private var englishForcedByField: Bool = false
    private var lastKeyboardType: UIKeyboardType?
    /// 用户点 × 关闭联想后，直到下一次上屏前不再从宿主文本重建联想
    private var predictionsDismissed: Bool = false

    /// 单次拼音串的按键上限，超出后忽略新按键
    private static let maxCompositionLength = 48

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
        applyLayoutPreference()
        dictation.isModuleEnabled = ClickTypePreferences.shared.voiceModuleEnabled
        candidateBar.showsVoiceButton = dictation.isModuleEnabled
        if dictation.isModuleEnabled && hasFullAccess {
            dictation.attachIfNeeded(to: view)
        }
        applyHeightMetrics()
        applyFieldTraits(force: true)
        syncAppearanceAndReturnKey()
        syncContextFromProxy()
        refreshCandidatesUI()
        updateAutoShift()
    }

    public override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // needsInputModeSwitchKey 仅在视图进入层级后才有效
        canvasView.showsGlobeKey = needsInputModeSwitchKey
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 红线保证：键盘收起瞬间强制释放 WebKit 麦克风轨道与端侧 Speech 会话，立即熄灭橙色指示点
        dictation.stopDictation()
        isListeningVoice = false
        // 收起时终止按压与连发定时器，并丢弃未上屏的拼音串，避免下次唤起时残留旧候选
        canvasView.cancelActiveTouch()
        engine.resetComposition()
        setDrawerOpen(false)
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
        // 主应用在分屏中改了布局偏好时，键盘仍在屏上也能跟上
        applyLayoutPreference()
        applyFieldTraits(force: false)
        syncAppearanceAndReturnKey()
        syncContextFromProxy()
        refreshCandidatesUI()
        updateAutoShift()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyHeightMetrics()
        syncAppearanceAndReturnKey()
    }

    // MARK: - Setup
    private func setupLayout() {
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backdrop)
        view.addSubview(candidateBar)
        view.addSubview(canvasView)

        // 竖屏总高 260pt（候选栏 44pt + 4 行键位 216pt，与系统键盘行距一致），横屏自动收紧；面板切换高度零跳变
        let hc = view.heightAnchor.constraint(equalToConstant: 260)
        hc.priority = UILayoutPriority(999)
        let bc = candidateBar.heightAnchor.constraint(equalToConstant: 44)
        heightConstraint = hc
        barHeightConstraint = bc

        NSLayoutConstraint.activate([
            hc,
            backdrop.topAnchor.constraint(equalTo: view.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            candidateBar.topAnchor.constraint(equalTo: view.topAnchor),
            candidateBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            candidateBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bc,

            canvasView.topAnchor.constraint(equalTo: candidateBar.bottomAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        candidateBar.onSelectCandidate = { [weak self] idx in
            self?.commitCandidate(at: idx)
        }
        candidateBar.onToggleDrawer = { [weak self] in
            guard let self else { return }
            self.setDrawerOpen(!self.isDrawerOpen)
            self.refreshCandidatesUI()
        }
        candidateBar.onTapVoiceButton = { [weak self] in
            self?.toggleOfflineDictation()
        }
        candidateBar.onDismissPredictions = { [weak self] in
            guard let self else { return }
            self.predictionsDismissed = true
            self.engine.setContext("")
            self.refreshCandidatesUI()
        }
        candidateBar.onTapThemeButton = { [weak self] in
            self?.cycleTheme()
        }

        canvasView.onSelectGridCandidate = { [weak self] idx in
            self?.commitCandidate(at: idx)
        }
        canvasView.onKeyAction = { [weak self] action in
            self?.handleKeyAction(action)
        }
        // 地球键必须由真实控件的全部触摸事件驱动，系统据此区分轻点切换与长按弹出输入法列表
        canvasView.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    }

    private func applyHeightMetrics() {
        // iPhone 横屏为 compact 纵向尺寸类：压缩候选栏与键高，给宿主内容留出空间
        let compact = traitCollection.verticalSizeClass == .compact
        let barH: CGFloat = compact ? 38 : 44
        let keysH: CGFloat = compact ? 160 : 216
        if barHeightConstraint?.constant != barH {
            barHeightConstraint?.constant = barH
        }
        if heightConstraint?.constant != barH + keysH {
            heightConstraint?.constant = barH + keysH
        }
        canvasView.calloutHeadroom = barH
    }

    private func setupEngine() {
        let prefs = ClickTypePreferences.shared
        let dictPath = prefs.bundledPKDictPath()
        let walPath = prefs.userWalFileURL(hasFullAccess: hasFullAccess).path
        engineReady = engine.mountDictionary(pkdictPath: dictPath, walPath: walPath)
        canvasView.isShuangpin = prefs.shuangpinEnabled
        if !engineReady {
            canvasView.isEnglish = true
            candidateBar.showNotice("词库未能加载，已切换为直接输入字母")
        }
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
            case .idle:
                self.isListeningVoice = false
            case .unavailable(let reason):
                self.isListeningVoice = false
                self.candidateBar.showNotice(reason)
            }
            self.candidateBar.setDictationState(st)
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

    // MARK: - Layout (全键盘 / 九键)
    /// 中文输入是否使用九键布局
    private var usesT9: Bool {
        engineReady && ClickTypePreferences.shared.t9Enabled
    }

    /// 当前语言对应的字母面板：中文九键用 `.t9`，其余用 26 键
    /// 以引擎实际所处模式为准（而非实时读取偏好），保证面板与引擎始终一致
    private var letterLayer: ClickTypeCanvasView.LayerMode {
        (engine.isT9 && !canvasView.isEnglish) ? .t9 : .alpha
    }

    private var isOnLetterLayer: Bool {
        canvasView.layerMode == .alpha || canvasView.layerMode == .t9
    }

    private func applyLayoutPreference() {
        let wantT9 = usesT9
        if engine.isT9 != wantT9 {
            // 切换布局前把未上屏内容落定，引擎随后会丢弃旧按键串
            commitPendingComposition()
            engine.setT9(wantT9)
        }
        if isOnLetterLayer {
            canvasView.setLayerMode(letterLayer)
        }
    }

    private func toggleKeyboardLayout() {
        guard engineReady else { return }
        let prefs = ClickTypePreferences.shared
        prefs.t9Enabled.toggle()
        if canvasView.isEnglish && prefs.t9Enabled {
            // 九键用于中文：切到九键时一并回到中文
            canvasView.isEnglish = false
            canvasView.shiftState = .off
            englishForcedByField = false
        }
        applyLayoutPreference()
        refreshCandidatesUI()
        candidateBar.showNotice(prefs.t9Enabled ? "已切换为九键" : "已切换为全键盘", duration: 1.4)
    }

    // MARK: - Dictation & Theme
    private func toggleOfflineDictation() {
        if isListeningVoice {
            dictation.stopDictation()
            isListeningVoice = false
        } else {
            // 听写文本直接写入光标处，先把未上屏的拼音串落定，避免两者交错
            commitPendingComposition()
            setDrawerOpen(false)
            refreshCandidatesUI()
            // 先挂载 1x1 透明采音桥再启动纯端侧离线听写
            if hasFullAccess {
                dictation.attachIfNeeded(to: view)
            }
            dictation.startDictation(hasFullAccess: hasFullAccess)
        }
    }

    private func cycleTheme() {
        let prefs = ClickTypePreferences.shared
        let next = prefs.themeID.next
        prefs.themeID = next
        syncAppearanceAndReturnKey()
        candidateBar.showNotice("主题 · \(next.displayName)", duration: 1.4)
    }

    // MARK: - Composition
    private func setDrawerOpen(_ open: Bool) {
        let shouldOpen = open && !engine.candidates.isEmpty
        isDrawerOpen = shouldOpen
        canvasView.showCandidateDrawer(shouldOpen, candidates: shouldOpen ? engine.candidates : [])
    }

    private func insertCommitted(_ text: String) {
        guard !text.isEmpty else { return }
        predictionsDismissed = false
        textDocumentProxy.insertText(text)
    }

    private func commitCandidate(at index: Int) {
        guard index >= 0, index < engine.candidates.count else { return }
        let word = engine.selectCandidate(at: index)
        if !word.isEmpty {
            insertCommitted(word)
            lastCommittedTail = word
        }
        // 分段上屏后仍有剩余拼音：抽屉保持展开并刷新；否则收起
        setDrawerOpen(isDrawerOpen && !engine.rawPinyin.isEmpty)
        refreshCandidatesUI()
    }

    /// 将未上屏的拼音串以字母形式（去掉分隔符）上屏；九键取首选解析出的拼音
    private func commitRawComposition() {
        guard !engine.rawPinyin.isEmpty else { return }
        insertCommitted(engine.compositionLiteral)
        engine.resetComposition()
        engine.setContext("")
        lastCommittedTail = ""
        setDrawerOpen(false)
    }

    /// 以首选候选逐段上屏全部拼音串；无候选时退回原样字母上屏
    private func commitPendingComposition() {
        var remaining = engine.rawPinyin.count
        while remaining > 0 {
            guard !engine.candidates.isEmpty else {
                commitRawComposition()
                return
            }
            let word = engine.selectCandidate(at: 0)
            if !word.isEmpty {
                insertCommitted(word)
                lastCommittedTail = word
            }
            let now = engine.rawPinyin.count
            if now >= remaining {
                // 引擎未消费任何按键：兜底退出，杜绝死循环
                commitRawComposition()
                return
            }
            remaining = now
        }
        setDrawerOpen(false)
    }

    // MARK: - Key Actions
    private func handleKeyAction(_ action: ClickTypeCanvasView.KeyAction) {
        if isListeningVoice {
            dictation.stopDictation()
            isListeningVoice = false
        }

        switch action {
        case .letter(let ch, let nx, let ny, let kw, let kh):
            let shifted = canvasView.shiftState != .off
            if canvasView.isEnglish || !engineReady {
                insertCommitted(shifted ? String(ch).uppercased() : String(ch))
                consumeOneShotShift()
            } else if shifted {
                // 中文模式下按住大写：直接输入大写字母，不进入拼音串
                commitRawComposition()
                insertCommitted(String(ch).uppercased())
                consumeOneShotShift()
                refreshCandidatesUI()
            } else {
                if engine.rawPinyin.isEmpty {
                    syncContextFromProxy()
                }
                guard engine.rawPinyin.count < Self.maxCompositionLength else { return }
                engine.pushKey(ch, normX: nx, normY: ny, keyW: kw, keyH: kh)
                if isDrawerOpen {
                    setDrawerOpen(true)
                }
                refreshCandidatesUI()
            }

        case .symbol(let sym):
            if sym == "'" && !canvasView.isEnglish && !engine.rawPinyin.isEmpty {
                // 拼音串中的撇号是音节分隔符（如 xi'an）
                engine.pushKey("'")
                refreshCandidatesUI()
                return
            }
            commitPendingComposition()
            insertCommitted(sym)
            engine.setContext("")
            lastCommittedTail = ""
            refreshCandidatesUI()
            updateAutoShift()

        case .shift:
            handleShiftTap()

        case .backspace:
            if engine.backspace() {
                if engine.rawPinyin.isEmpty {
                    setDrawerOpen(false)
                } else if isDrawerOpen {
                    setDrawerOpen(true)
                }
            } else {
                textDocumentProxy.deleteBackward()
                lastCommittedTail = ""
                syncContextFromProxy()
                updateAutoShift()
            }
            refreshCandidatesUI()

        case .toggle123:
            switch canvasView.layerMode {
            case .alpha:
                commitPendingComposition()
                canvasView.setLayerMode(.numbers(moreSymbols: false))
            case .t9:
                // 九键用户的 123 是九宫格数字键盘（与微信一致）
                commitPendingComposition()
                canvasView.setLayerMode(.numpad)
            default:
                canvasView.setLayerMode(letterLayer)
            }
            refreshCandidatesUI()

        case .secondaryMode:
            switch canvasView.layerMode {
            case .alpha, .t9:
                toggleEnglishMode()
            case .numbers:
                canvasView.setLayerMode(.emoji)
            case .emoji:
                canvasView.setLayerMode(.numbers(moreSymbols: false))
            case .numpad:
                canvasView.setLayerMode(letterLayer)
            }

        case .t9Key(let digit):
            guard engine.rawPinyin.count < Self.maxCompositionLength else { return }
            if engine.rawPinyin.isEmpty {
                syncContextFromProxy()
            }
            engine.pushKey(digit)
            if isDrawerOpen {
                setDrawerOpen(true)
            }
            refreshCandidatesUI()

        case .t9One:
            if engine.rawPinyin.isEmpty {
                canvasView.setLayerMode(.numbers(moreSymbols: false))
            } else {
                engine.pushKey("'")
                refreshCandidatesUI()
            }

        case .selectT9Option(let index):
            engine.selectT9Option(at: index)
            if isDrawerOpen {
                setDrawerOpen(true)
            }
            refreshCandidatesUI()

        case .clearComposition:
            if !engine.rawPinyin.isEmpty {
                engine.resetComposition()
                setDrawerOpen(false)
            } else {
                // 空闲时「重输」清掉联想词
                engine.setContext("")
                lastCommittedTail = ""
            }
            refreshCandidatesUI()

        case .openEmoji:
            commitPendingComposition()
            canvasView.setLayerMode(.emoji)
            refreshCandidatesUI()

        case .openSymbols:
            commitPendingComposition()
            canvasView.setLayerMode(.numbers(moreSymbols: false))
            refreshCandidatesUI()

        case .backToLetters:
            canvasView.setLayerMode(letterLayer)

        case .toggleLayout:
            toggleKeyboardLayout()

        case .toggleMoreSymbols:
            if case .numbers(let more) = canvasView.layerMode {
                canvasView.setLayerMode(.numbers(moreSymbols: !more))
            }

        case .space:
            if !engine.rawPinyin.isEmpty {
                if engine.candidates.isEmpty {
                    commitRawComposition()
                    refreshCandidatesUI()
                } else {
                    commitCandidate(at: 0)
                }
            } else {
                insertSpace()
                engine.setContext("")
                lastCommittedTail = ""
                // 与系统键盘一致：在符号面板敲空格后自动回到字母面板
                if case .numbers = canvasView.layerMode {
                    canvasView.setLayerMode(letterLayer)
                }
                refreshCandidatesUI()
                updateAutoShift()
            }

        case .moveCursor(let offset):
            if engine.rawPinyin.isEmpty {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
                lastCommittedTail = ""
            }

        case .returnKey:
            if !engine.rawPinyin.isEmpty {
                commitRawComposition()
            } else {
                textDocumentProxy.insertText("\n")
                engine.setContext("")
                lastCommittedTail = ""
            }
            refreshCandidatesUI()
            updateAutoShift()
        }
    }

    /// 英文模式下连按两次空格自动替换为句号 + 空格
    private func insertSpace() {
        if canvasView.isEnglish,
           let before = textDocumentProxy.documentContextBeforeInput,
           before.hasSuffix(" "),
           let prev = before.dropLast().last,
           prev.isLetter || prev.isNumber {
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
        } else {
            textDocumentProxy.insertText(" ")
        }
    }

    // MARK: - Shift & Language
    private func handleShiftTap() {
        let now = Date().timeIntervalSinceReferenceDate
        switch canvasView.shiftState {
        case .off:
            // 自动大写状态下的双击：第一下关闭、第二下紧随其后，同样视为锁定大写
            canvasView.shiftState = (now - lastShiftTapAt < 0.35) ? .locked : .once
        case .once:
            // 0.35s 内双击锁定大写，否则关闭
            canvasView.shiftState = (now - lastShiftTapAt < 0.35) ? .locked : .off
        case .locked:
            canvasView.shiftState = .off
        }
        lastShiftTapAt = now
    }

    private func consumeOneShotShift() {
        if canvasView.shiftState == .once {
            canvasView.shiftState = .off
        }
    }

    /// 英文模式按宿主输入框的 autocapitalizationType 自动大写句首 / 词首
    private func updateAutoShift() {
        guard canvasView.isEnglish, canvasView.shiftState != .locked else { return }
        canvasView.shiftState = shouldAutoCapitalize() ? .once : .off
    }

    private func shouldAutoCapitalize() -> Bool {
        guard canvasView.isEnglish, let type = textDocumentProxy.autocapitalizationType else { return false }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        switch type {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            guard let last = before.last else { return true }
            return last.isWhitespace
        case .sentences:
            guard let last = before.last else { return true }
            if last.isNewline { return true }
            guard last == " " else { return false }
            let trimmed = before.reversed().drop(while: { $0 == " " })
            guard let terminator = trimmed.first else { return true }
            return terminator == "." || terminator == "!" || terminator == "?"
        @unknown default:
            return false
        }
    }

    private func toggleEnglishMode() {
        guard engineReady else {
            candidateBar.showNotice("词库未能加载，当前仅支持直接输入字母")
            return
        }
        commitPendingCompositionForLanguageSwitch()
        canvasView.isEnglish.toggle()
        englishForcedByField = false
        canvasView.shiftState = .off
        canvasView.setLayerMode(letterLayer)
        engine.setContext("")
        lastCommittedTail = ""
        refreshCandidatesUI()
        updateAutoShift()
    }

    /// 切换中/英时的未上屏内容：全拼保留字母原样上屏（常用于临时输入英文单词），九键以首选候选上屏
    private func commitPendingCompositionForLanguageSwitch() {
        if engine.isT9 {
            commitPendingComposition()
        } else {
            commitRawComposition()
        }
    }

    /// 根据宿主输入框类型选择初始面板：数字类直接进入数字面板，网址 / 邮箱类自动切到英文
    private func applyFieldTraits(force: Bool) {
        let type = textDocumentProxy.keyboardType ?? .default
        guard force || type != lastKeyboardType else { return }
        lastKeyboardType = type

        switch type {
        case .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad:
            canvasView.setLayerMode(.numpad)
        case .numbersAndPunctuation:
            canvasView.setLayerMode(.numbers(moreSymbols: false))
        default:
            switch canvasView.layerMode {
            case .numbers, .numpad:
                canvasView.setLayerMode(letterLayer)
            default:
                break
            }
        }

        let wantsLatin: Bool
        switch type {
        case .URL, .emailAddress, .asciiCapable, .webSearch, .twitter:
            wantsLatin = true
        default:
            wantsLatin = false
        }
        if wantsLatin && !canvasView.isEnglish {
            // 此时代理已指向新输入框：未上屏的拼音属于上一个输入框，直接丢弃而不是写进新输入框
            engine.resetComposition()
            engine.setContext("")
            lastCommittedTail = ""
            setDrawerOpen(false)
            canvasView.isEnglish = true
            englishForcedByField = true
            if isOnLetterLayer { canvasView.setLayerMode(letterLayer) }
        } else if !wantsLatin && englishForcedByField && engineReady {
            canvasView.isEnglish = false
            canvasView.shiftState = .off
            englishForcedByField = false
            if isOnLetterLayer { canvasView.setLayerMode(letterLayer) }
        }
    }

    // MARK: - Context & UI Sync
    /// 仅当宿主文本不再以本键盘最近上屏的词结尾时（用户移动了光标、切换了输入框、应用清空了文本等），
    /// 才用光标前的文字重建引擎上下文；否则保留引擎内部更精确的词级上下文与联想结果。
    private func syncContextFromProxy() {
        guard engine.rawPinyin.isEmpty, !predictionsDismissed else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if !lastCommittedTail.isEmpty && before.hasSuffix(lastCommittedTail) {
            return
        }
        lastCommittedTail = ""
        if let last = before.unicodeScalars.last, (0x4E00...0x9FFF).contains(last.value) {
            engine.setContext(String(Character(last)))
        } else {
            engine.setContext("")
        }
    }

    private func refreshCandidatesUI() {
        if isDrawerOpen && engine.candidates.isEmpty {
            setDrawerOpen(false)
        }
        let composing = !engine.rawPinyin.isEmpty
        let pinyin = composing ? engine.segmentedPinyin : ""
        candidateBar.setCandidates(engine.candidates, pinyin: pinyin, drawerExpanded: isDrawerOpen)
        canvasView.isComposing = composing
        canvasView.t9Options = (composing && engine.isT9) ? engine.t9Options : []
        syncReturnKey()
    }

    private func syncAppearanceAndReturnKey() {
        let systemDark = traitCollection.userInterfaceStyle == .dark || textDocumentProxy.keyboardAppearance == .dark
        let theme = ClickTypePreferences.shared.resolvedTheme(systemIsDark: systemDark)

        view.backgroundColor = theme.backgroundBottom
        backdrop.apply(theme: theme)
        candidateBar.applyTheme(theme)
        canvasView.applyTheme(theme)
        syncReturnKey()
    }

    /// 根据宿主输入框 returnKeyType 动态切换回车键文案与样式
    private func syncReturnKey() {
        if !engine.rawPinyin.isEmpty {
            // 拼音串未上屏时，回车用于把字母原样上屏
            canvasView.returnKeyTitle = "确定"
            canvasView.returnKeyIsAction = false
            canvasView.returnKeyEnabled = true
            return
        }

        var isAction = true
        switch textDocumentProxy.returnKeyType {
        case .send: canvasView.returnKeyTitle = "发送"
        case .search, .google, .yahoo: canvasView.returnKeyTitle = "搜索"
        case .go, .route: canvasView.returnKeyTitle = "前往"
        case .done: canvasView.returnKeyTitle = "完成"
        case .next: canvasView.returnKeyTitle = "下一项"
        case .join: canvasView.returnKeyTitle = "加入"
        case .continue: canvasView.returnKeyTitle = "继续"
        default:
            canvasView.returnKeyTitle = "换行"
            isAction = false
        }
        canvasView.returnKeyIsAction = isAction
        let autoDisable = textDocumentProxy.enablesReturnKeyAutomatically ?? false
        canvasView.returnKeyEnabled = !(autoDisable && !textDocumentProxy.hasText)
    }
}

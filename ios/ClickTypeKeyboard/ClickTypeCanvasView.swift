import UIKit

/// 原生高性能多键盘画布：支持微信规范九宫格拼音（含左侧标点/音节筛选列）、全键盘 26 键（含上标下滑输入与不裁切放大气泡）、双拼、五笔、笔画、60fps 手写板、韩语二套式、日语罗马音及欧洲重音键盘
@MainActor
public final class ClickTypeCanvasView: UIView {

    public enum LayerMode: Equatable {
        case primary
        case numbers(moreSymbols: Bool)
    }

    public enum ShiftState: Equatable {
        case off
        case oneShot
        case capsLock
    }

    public enum KeyAction {
        case letter(Character, normX: Float, normY: Float, keyW: Float, keyH: Float)
        case t9Digit(Character)          // '1'..'9'
        case strokeKey(Character)        // '1'..'5' or '*'
        case symbol(String, autoReturnPrimary: Bool)
        case shift
        case backspace
        case retype                      // 重输 / 重写
        case toggle123
        case toggleMoreSymbols           // 打开符号面板或切换 #+=
        case openEmojiPanel
        case openSymbolsPanel
        case openKeyboardSelector
        case toggleLanguage              // 中/英
        case nextSystemKeyboard          // 🌐 地球键（iPad / 非全面屏机型）
        case space
        case longPressVoice              // 长按空格唤起语音输入
        case moveCursor(offset: Int)
        case returnKey
    }

    public var onKeyAction: ((KeyAction) -> Void)?
    public var onSelectT9Syllable: ((Int) -> Void)?
    public var onHandwritingStrokesChanged: (([[CGPoint]]) -> Void)?
    public var onSelectGridCandidate: ((Int, ClickTypeCandidate) -> Void)?
    public var onCloseDrawer: (() -> Void)?

    public weak var externalBubbleHost: UIView? {
        didSet { mountBubbleToHost() }
    }

    public private(set) var layerMode: LayerMode = .primary
    public var keyboardMode: ClickTypeKeyboardMode = .t9Pinyin {
        didSet {
            if oldValue != keyboardMode {
                clearHandwritingStrokes(notify: false)
                syncOverlayVisibility()
                rebuildKeySpec()
                setNeedsDisplay()
            }
        }
    }
    public var isEnglish: Bool = false {
        didSet {
            syncOverlayVisibility()
            rebuildKeySpec()
            setNeedsDisplay()
        }
    }
    public var shiftState: ShiftState = .off {
        didSet { rebuildKeySpec(); setNeedsDisplay() }
    }
    public var isComposing: Bool = false {
        didSet {
            if oldValue != isComposing {
                refreshT9LeftStrip()
                rebuildKeySpec()
                setNeedsDisplay()
            }
        }
    }
    public var needsGlobeKey: Bool = false {
        didSet { rebuildKeySpec(); setNeedsDisplay() }
    }
    public var returnKeyTitle: String = "换行" {
        didSet { rebuildKeySpec(); setNeedsDisplay() }
    }
    public var handwritingLookupMode: Bool = false {
        didSet { handwritingView.showLookupHint = handwritingLookupMode }
    }

    private struct KeySpec {
        let id: String
        let label: String
        let sublabel: String?
        let superscript: String?
        let frame: CGRect
        let isFunctional: Bool
        let isPrimaryReturn: Bool
        let isDisabled: Bool
    }

    private var keySpecs: [KeySpec] = []
    private var activeKeyID: String?
    private var touchBeganKeyID: String?
    private var touchStartPt: CGPoint = .zero
    private var isSwipingSuperscript: Bool = false
    private var didTriggerLongPress: Bool = false
    private var isDark: Bool = false

    // T9 Left Column (Scrollable Punctuation Strip / Syllable Filter List)
    private let t9LeftCard = UIView()
    private let t9LeftScroll = UIScrollView()
    private var t9Syllables: [String] = []
    private var t9SelectedIndex: Int = 0
    private let idlePunctuations = ["，", "。", "？", "！", "、", "：", "；", "…"]

    // 60fps Smooth Handwriting Canvas
    private let handwritingView = HandwritingPadCanvas()

    // Unclipped Popout Magnifier Bubble (80ms linger)
    private let calloutBubble = UILabel()
    private var bubbleHideWorkItem: DispatchWorkItem?
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    // Timers: Backspace repeat & Space/Key long-press
    private var backspaceDelayTimer: Timer?
    private var backspaceRepeatTimer: Timer?
    private var backspaceTicks: Int = 0
    private var longPressTimer: Timer?

    // Spacebar cursor trackpad state
    private var isTrackingSpace: Bool = false
    private var spaceDragged: Bool = false
    private var spaceStartX: CGFloat = 0
    private var spaceLastStepX: CGFloat = 0

    // Candidate Grid Drawer (with built-in Backspace so user is never trapped!)
    private let drawerContainer = UIView()
    private let filterSeg = UISegmentedControl(items: ["全部", "单字", "词组"])
    private let drawerBackspaceBtn = UIButton(type: .system)
    private let collapseBtn = UIButton(type: .system)
    private let drawerScroll = UIScrollView()
    private var drawerCandidates: [ClickTypeCandidate] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        // 核心防压扁修复：强制 bounds 变化时重新绘制，彻底杜绝 CALayer 位图缩放压扁
        self.contentMode = .redraw
        self.isMultipleTouchEnabled = false
        self.isOpaque = true
        self.clipsToBounds = false

        setupT9LeftStrip()
        setupHandwritingPad()
        setupCalloutBubble()
        setupDrawerOverlay()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupT9LeftStrip() {
        t9LeftCard.layer.cornerRadius = 7
        t9LeftCard.clipsToBounds = true
        addSubview(t9LeftCard)

        t9LeftScroll.showsVerticalScrollIndicator = false
        t9LeftScroll.alwaysBounceVertical = true
        t9LeftCard.addSubview(t9LeftScroll)
    }

    private func setupHandwritingPad() {
        handwritingView.layer.cornerRadius = 8
        handwritingView.isHidden = true
        handwritingView.onStrokesUpdated = { [weak self] strokes in
            self?.onHandwritingStrokesChanged?(strokes)
        }
        addSubview(handwritingView)
    }

    private func setupCalloutBubble() {
        calloutBubble.font = .systemFont(ofSize: 24, weight: .semibold)
        calloutBubble.textAlignment = .center
        calloutBubble.layer.cornerRadius = 10
        calloutBubble.layer.masksToBounds = false
        calloutBubble.layer.shadowColor = UIColor.black.cgColor
        calloutBubble.layer.shadowOpacity = 0.20
        calloutBubble.layer.shadowOffset = CGSize(width: 0, height: 3)
        calloutBubble.layer.shadowRadius = 6
        calloutBubble.isHidden = true
        calloutBubble.isUserInteractionEnabled = false
        addSubview(calloutBubble)
    }

    private func mountBubbleToHost() {
        let host = externalBubbleHost ?? self
        if calloutBubble.superview !== host {
            host.addSubview(calloutBubble)
        }
    }

    private func setupDrawerOverlay() {
        drawerContainer.isHidden = true
        addSubview(drawerContainer)

        filterSeg.selectedSegmentIndex = 0
        filterSeg.addTarget(self, action: #selector(handleFilterChanged), for: .valueChanged)
        drawerContainer.addSubview(filterSeg)

        drawerBackspaceBtn.setTitle("⌫", for: .normal)
        drawerBackspaceBtn.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        drawerBackspaceBtn.layer.cornerRadius = 7
        drawerBackspaceBtn.addTarget(self, action: #selector(handleDrawerBackspaceDown), for: .touchDown)
        drawerBackspaceBtn.addTarget(self, action: #selector(handleDrawerBackspaceUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        drawerContainer.addSubview(drawerBackspaceBtn)

        collapseBtn.setTitle("收起 ↑", for: .normal)
        collapseBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        collapseBtn.layer.cornerRadius = 7
        collapseBtn.addTarget(self, action: #selector(handleCollapseTap), for: .touchUpInside)
        drawerContainer.addSubview(collapseBtn)

        drawerContainer.addSubview(drawerScroll)
    }

    public func setLayerMode(_ mode: LayerMode) {
        self.layerMode = mode
        syncOverlayVisibility()
        rebuildKeySpec()
        setNeedsDisplay()
    }

    public func updateT9Syllables(_ syllables: [String], selectedIndex: Int) {
        self.t9Syllables = syllables
        self.t9SelectedIndex = selectedIndex
        refreshT9LeftStrip()
    }

    public func clearHandwritingStrokes(notify: Bool = true) {
        handwritingView.clearAll(notify: notify)
    }

    public var hasHandwritingStrokes: Bool {
        !handwritingView.strokes.isEmpty
    }

    public func applyTheme(dark: Bool) {
        self.isDark = dark
        let bg = ClickTypePalette.keyboardBackground(dark: dark)
        backgroundColor = bg
        drawerContainer.backgroundColor = bg
        t9LeftCard.backgroundColor = ClickTypePalette.funcKeyBackground(dark: dark)
        handwritingView.applyTheme(dark: dark)

        drawerBackspaceBtn.backgroundColor = ClickTypePalette.funcKeyBackground(dark: dark)
        drawerBackspaceBtn.setTitleColor(ClickTypePalette.keyForeground(dark: dark), for: .normal)
        collapseBtn.backgroundColor = ClickTypePalette.funcKeyBackground(dark: dark)
        collapseBtn.setTitleColor(ClickTypePalette.keyForeground(dark: dark), for: .normal)

        calloutBubble.backgroundColor = ClickTypePalette.popupBackground(dark: dark)
        calloutBubble.textColor = ClickTypePalette.keyForeground(dark: dark)

        refreshT9LeftStrip()
        if !drawerContainer.isHidden {
            reloadDrawerGrid()
        }
        setNeedsDisplay()
    }

    public func showCandidateDrawer(_ show: Bool, candidates: [ClickTypeCandidate]) {
        self.drawerCandidates = candidates
        drawerContainer.isHidden = !show
        if show {
            bringSubviewToFront(drawerContainer)
            reloadDrawerGrid()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        rebuildKeySpec()
        syncOverlayVisibility()
        refreshT9LeftStrip()

        drawerContainer.frame = bounds
        filterSeg.frame = CGRect(x: 8, y: 4, width: 162, height: 28)
        collapseBtn.frame = CGRect(x: bounds.width - 66, y: 4, width: 58, height: 28)
        drawerBackspaceBtn.frame = CGRect(x: collapseBtn.frame.minX - 50, y: 4, width: 44, height: 28)
        drawerScroll.frame = CGRect(x: 8, y: 38, width: max(0, bounds.width - 16), height: max(0, bounds.height - 42))
        if !drawerContainer.isHidden {
            reloadDrawerGrid()
        }
        setNeedsDisplay()
    }

    // MARK: - T9 Left Column & Handwriting Overlay Positioning
    private var usesFiveColumnGrid: Bool {
        guard layerMode == .primary else { return false }
        if keyboardMode == .t9Pinyin && !isEnglish { return true }
        if keyboardMode == .stroke && !isEnglish { return true }
        return false
    }

    private var usesHandwritingCanvas: Bool {
        layerMode == .primary && keyboardMode == .handwriting && !isEnglish
    }

    private func syncOverlayVisibility() {
        t9LeftCard.isHidden = !(usesFiveColumnGrid || usesHandwritingCanvas)
        handwritingView.isHidden = !usesHandwritingCanvas
    }

    private func refreshT9LeftStrip() {
        guard !t9LeftCard.isHidden, t9LeftCard.bounds.height > 20 else { return }
        t9LeftScroll.frame = t9LeftCard.bounds
        t9LeftScroll.subviews.forEach { $0.removeFromSuperview() }

        let slotH = t9LeftCard.bounds.height / 4.0
        if keyboardMode == .t9Pinyin && isComposing && !t9Syllables.isEmpty {
            for (idx, syll) in t9Syllables.enumerated() {
                let btn = UIButton(type: .system)
                btn.tag = idx
                btn.frame = CGRect(x: 2, y: CGFloat(idx) * slotH + 1, width: t9LeftCard.bounds.width - 4, height: slotH - 2)
                btn.setTitle(syll, for: .normal)
                let active = (idx == t9SelectedIndex)
                btn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: active ? .semibold : .regular)
                btn.layer.cornerRadius = 6
                if active {
                    btn.backgroundColor = ClickTypePalette.activeSyllableBackground(dark: isDark)
                }
                btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
                btn.addTarget(self, action: #selector(handleT9SyllableTap(_:)), for: .touchUpInside)
                t9LeftScroll.addSubview(btn)
            }
            t9LeftScroll.contentSize = CGSize(width: t9LeftCard.bounds.width, height: max(t9LeftCard.bounds.height, CGFloat(t9Syllables.count) * slotH))
        } else {
            for (idx, punct) in idlePunctuations.enumerated() {
                let btn = UIButton(type: .system)
                btn.frame = CGRect(x: 2, y: CGFloat(idx) * slotH + 1, width: t9LeftCard.bounds.width - 4, height: slotH - 2)
                btn.setTitle(punct, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 16, weight: .regular)
                btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
                btn.addTarget(self, action: #selector(handleLeftPunctTap(_:)), for: .touchUpInside)
                t9LeftScroll.addSubview(btn)
            }
            t9LeftScroll.contentSize = CGSize(width: t9LeftCard.bounds.width, height: CGFloat(idlePunctuations.count) * slotH)
        }
    }

    @objc private func handleT9SyllableTap(_ sender: UIButton) {
        if ClickTypePreferences.shared.hapticEnabled { haptic.impactOccurred() }
        onSelectT9Syllable?(sender.tag)
    }

    @objc private func handleLeftPunctTap(_ sender: UIButton) {
        guard let sym = sender.title(for: .normal), !sym.isEmpty else { return }
        if ClickTypePreferences.shared.hapticEnabled { haptic.impactOccurred() }
        onKeyAction?(.symbol(sym, autoReturnPrimary: false))
    }

    // MARK: - Candidate Drawer Grid
    private func reloadDrawerGrid() {
        drawerScroll.subviews.forEach { $0.removeFromSuperview() }
        let mode = filterSeg.selectedSegmentIndex
        let filtered = drawerCandidates.enumerated().filter { (_, c) in
            if mode == 1 { return c.word.count == 1 }
            if mode == 2 { return c.word.count > 1 }
            return true
        }

        let cols = 4
        let gap: CGFloat = 6
        let cellW = max(44, (drawerScroll.bounds.width - CGFloat(cols - 1) * gap) / CGFloat(cols))
        let cellH: CGFloat = 38

        var col = 0
        var row = 0
        for (origIdx, cand) in filtered {
            let span = cand.word.count >= 4 ? min(cols, 2) : 1
            if col + span > cols {
                col = 0
                row += 1
            }
            let btn = UIButton(type: .system)
            btn.tag = origIdx
            btn.frame = CGRect(
                x: CGFloat(col) * (cellW + gap),
                y: CGFloat(row) * (cellH + gap),
                width: cellW * CGFloat(span) + CGFloat(span - 1) * gap,
                height: cellH
            )
            btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
            btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            btn.setTitle(cand.word, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 15, weight: origIdx == 0 ? .semibold : .regular)
            btn.layer.cornerRadius = 7
            btn.addTarget(self, action: #selector(handleDrawerCandTap(_:)), for: .touchUpInside)
            drawerScroll.addSubview(btn)

            col += span
            if col >= cols {
                col = 0
                row += 1
            }
        }
        let totalRows = col == 0 ? row : (row + 1)
        drawerScroll.contentSize = CGSize(width: drawerScroll.bounds.width, height: CGFloat(totalRows) * (cellH + gap) + 6)
    }

    @objc private func handleFilterChanged() { reloadDrawerGrid() }
    @objc private func handleCollapseTap() { onCloseDrawer?() }

    @objc private func handleDrawerCandTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < drawerCandidates.count else { return }
        onSelectGridCandidate?(idx, drawerCandidates[idx])
    }

    @objc private func handleDrawerBackspaceDown() {
        onKeyAction?(.backspace)
        startBackspaceRepeat()
    }

    @objc private func handleDrawerBackspaceUp() {
        stopBackspaceRepeat()
    }

    // MARK: - Proportional Dynamic Key Layout Builder (Zero Hardcoded Overflow / Zero Squashing)
    private func rebuildKeySpec() {
        let w = bounds.width
        let h = bounds.height
        guard w > 60, h > 80 else { return }

        var specs: [KeySpec] = []
        let sidePad: CGFloat = 5
        let topPad: CGFloat = 5
        let bottomPad: CGFloat = 5
        let hGap: CGFloat = 5
        let vGap: CGFloat = min(7, max(4, h * 0.03))
        let usableW = w - sidePad * 2
        let usableH = h - topPad - bottomPad
        let keyH = (usableH - vGap * 3) / 4.0

        func rowY(_ r: Int) -> CGFloat {
            topPad + CGFloat(r) * (keyH + vGap)
        }

        let enterLabel = (isComposing || (usesHandwritingCanvas && hasHandwritingStrokes)) ? "确定" : returnKeyTitle

        switch layerMode {
        case .numbers(let more):
            buildNumbersLayer(&specs, w: w, sidePad: sidePad, usableW: usableW, hGap: hGap, keyH: keyH, rowY: rowY, more: more, enterLabel: enterLabel)

        case .primary:
            if usesFiveColumnGrid {
                buildFiveColumnGrid(&specs, sidePad: sidePad, usableW: usableW, hGap: hGap, vGap: vGap, keyH: keyH, rowY: rowY, enterLabel: enterLabel)
            } else if usesHandwritingCanvas {
                buildHandwritingLayout(&specs, sidePad: sidePad, usableW: usableW, hGap: hGap, vGap: vGap, keyH: keyH, rowY: rowY, enterLabel: enterLabel)
            } else {
                buildQwerty26Layout(&specs, w: w, sidePad: sidePad, usableW: usableW, hGap: hGap, keyH: keyH, rowY: rowY, enterLabel: enterLabel)
            }
        }

        self.keySpecs = specs
    }

    // 1. WeChat Spec 5-Column Grid (`t9_pinyin` & `stroke`, weights [0.16, 0.226, 0.226, 0.226, 0.162])
    private func buildFiveColumnGrid(
        _ specs: inout [KeySpec],
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        vGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        enterLabel: String
    ) {
        let totalColsW = usableW - hGap * 4
        let weights: [CGFloat] = [0.160, 0.226, 0.226, 0.226, 0.162]
        var colX: [CGFloat] = []
        var colW: [CGFloat] = []
        var cx = sidePad
        for wt in weights {
            let cw = totalColsW * wt
            colX.append(cx)
            colW.append(cw)
            cx += cw + hGap
        }

        // Left Column: Top 3-row strip card + Row 4 `符号`
        let stripH = keyH * 3 + vGap * 2
        t9LeftCard.frame = CGRect(x: colX[0], y: rowY(0), width: colW[0], height: stripH)
        specs.append(KeySpec(
            id: "fn:symbols", label: "符号", sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[0], y: rowY(3), width: colW[0], height: keyH),
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))

        if keyboardMode == .t9Pinyin {
            let t9Cells: [[(digit: String, main: String, sup: String)]] = [
                [("1", isComposing ? "'分词" : "@#", "1"), ("2", "ABC", "2"), ("3", "DEF", "3")],
                [("4", "GHI", "4"), ("5", "JKL", "5"), ("6", "MNO", "6")],
                [("7", "PQRS", "7"), ("8", "TUV", "8"), ("9", "WXYZ", "9")]
            ]
            for r in 0..<3 {
                for c in 0..<3 {
                    let cell = t9Cells[r][c]
                    specs.append(KeySpec(
                        id: "t9:\(cell.digit)", label: cell.main, sublabel: nil, superscript: cell.sup,
                        frame: CGRect(x: colX[c + 1], y: rowY(r), width: colW[c + 1], height: keyH),
                        isFunctional: false, isPrimaryReturn: false, isDisabled: false
                    ))
                }
            }
        } else {
            // Stroke 5-key layout (`一 丨 丿 / 丶 ㄥ * / ， 。 ？`)
            let strokeCells: [[(id: String, main: String, sub: String?)]] = [
                [("stk:1", "一", "横"), ("stk:2", "丨", "竖"), ("stk:3", "丿", "撇")],
                [("stk:4", "丶", "点捺"), ("stk:5", "ㄥ", "折"), ("stk:*", "＊", "通配")],
                [("sym:，", "，", nil), ("sym:。", "。", nil), ("sym:？", "？", nil)]
            ]
            for r in 0..<3 {
                for c in 0..<3 {
                    let cell = strokeCells[r][c]
                    specs.append(KeySpec(
                        id: cell.id, label: cell.main, sublabel: cell.sub, superscript: nil,
                        frame: CGRect(x: colX[c + 1], y: rowY(r), width: colW[c + 1], height: keyH),
                        isFunctional: false, isPrimaryReturn: false, isDisabled: false
                    ))
                }
            }
        }

        // Center Row 4: [123] [Space with mic hint] [中/英]
        specs.append(KeySpec(
            id: "fn:123", label: "123", sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[1], y: rowY(3), width: colW[1], height: keyH),
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))
        let spaceText = isTrackingSpace && spaceDragged ? "◀ 光标 ▶" : "空格"
        specs.append(KeySpec(
            id: "fn:space", label: spaceText, sublabel: nil, superscript: "🎙",
            frame: CGRect(x: colX[2], y: rowY(3), width: colW[2], height: keyH),
            isFunctional: false, isPrimaryReturn: false, isDisabled: false
        ))
        specs.append(KeySpec(
            id: "fn:lang", label: "中/英", sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[3], y: rowY(3), width: colW[3], height: keyH),
            isFunctional: false, isPrimaryReturn: false, isDisabled: false
        ))

        // Right Column: Row 0 `⌫`, Row 1 `重输`, Row 2 `😊`, Row 3 `换行 / 确定`
        specs.append(KeySpec(
            id: "fn:backspace", label: "⌫", sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[4], y: rowY(0), width: colW[4], height: keyH),
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))
        specs.append(KeySpec(
            id: "fn:retype", label: "重输", sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[4], y: rowY(1), width: colW[4], height: keyH),
            isFunctional: true, isPrimaryReturn: false, isDisabled: !isComposing
        ))
        specs.append(KeySpec(
            id: "fn:emoji", label: "😊", sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[4], y: rowY(2), width: colW[4], height: keyH),
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))
        specs.append(KeySpec(
            id: "fn:return", label: enterLabel, sublabel: nil, superscript: nil,
            frame: CGRect(x: colX[4], y: rowY(3), width: colW[4], height: keyH),
            isFunctional: true, isPrimaryReturn: true, isDisabled: false
        ))
    }

    // 2. Handwriting Layout (`手写键盘` / `手写找字`)
    private func buildHandwritingLayout(
        _ specs: inout [KeySpec],
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        vGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        enterLabel: String
    ) {
        let totalColsW = usableW - hGap * 4
        let weights: [CGFloat] = [0.15, 0.23, 0.23, 0.23, 0.16]
        var colX: [CGFloat] = []
        var colW: [CGFloat] = []
        var cx = sidePad
        for wt in weights {
            let cw = totalColsW * wt
            colX.append(cx)
            colW.append(cw)
            cx += cw + hGap
        }

        let stripH = keyH * 3 + vGap * 2
        t9LeftCard.frame = CGRect(x: colX[0], y: rowY(0), width: colW[0], height: stripH)
        let padW = colW[1] + colW[2] + colW[3] + hGap * 2
        handwritingView.frame = CGRect(x: colX[1], y: rowY(0), width: padW, height: stripH)

        specs.append(KeySpec(id: "fn:symbols", label: "符号", sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[0], y: rowY(3), width: colW[0], height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:123", label: "123", sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[1], y: rowY(3), width: colW[1], height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:space", label: "空格", sublabel: nil, superscript: "🎙",
                             frame: CGRect(x: colX[2], y: rowY(3), width: colW[2], height: keyH),
                             isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:kbSelect", label: "键盘", sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[3], y: rowY(3), width: colW[3], height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))

        specs.append(KeySpec(id: "fn:backspace", label: "⌫", sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[4], y: rowY(0), width: colW[4], height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:retype", label: "重写", sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[4], y: rowY(1), width: colW[4], height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: !hasHandwritingStrokes))
        specs.append(KeySpec(id: "fn:emoji", label: "😊", sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[4], y: rowY(2), width: colW[4], height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:return", label: enterLabel, sublabel: nil, superscript: nil,
                             frame: CGRect(x: colX[4], y: rowY(3), width: colW[4], height: keyH),
                             isFunctional: true, isPrimaryReturn: true, isDisabled: false))
    }

    // 3. WeChat Spec 26-Key QWERTY Layout (`qwerty_26_pinyin`, `shuangpin`, `wubi`, `japanese`, `korean`, `european`, `EN`)
    private func buildQwerty26Layout(
        _ specs: inout [KeySpec],
        w: CGFloat,
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        enterLabel: String
    ) {
        let row1: [(String, String)] = [("q","1"),("w","2"),("e","3"),("r","4"),("t","5"),("y","6"),("u","7"),("i","8"),("o","9"),("p","0")]
        let row2: [(String, String)] = [("a","-"),("s","/"),("d",":"),("f",";"),("g","("),("h",")"),("j","~"),("k","“"),("l","”")]
        let row3: [(String, String)] = [("z","@"),("x","."),("c","#"),("v","、"),("b","?"),("n","!"),("m","…")]

        let isUpper = (shiftState != .off)
        let isKorean = (keyboardMode == .korean && !isEnglish)

        func displayFor(_ key: String, sup: String) -> (main: String, topSup: String) {
            if isKorean, let ch = key.first, let pair = ClickTypeKoreanHangul.keyLabelMap[ch] {
                return (isUpper ? pair.shifted : pair.normal, key.uppercased())
            }
            let main = (isEnglish || keyboardMode == .european)
                ? (isUpper ? key.uppercased() : key.lowercased())
                : (isUpper ? key.uppercased() : key.uppercased())
            // WeChat 26-key Chinese shows crisp uppercase keycaps Q..M; English shows uppercase when shifted, lowercase when unshifted
            let finalMain: String
            if isEnglish || keyboardMode == .european || keyboardMode == .japanese {
                finalMain = isUpper ? key.uppercased() : key.lowercased()
            } else {
                finalMain = main
            }
            return (finalMain, sup)
        }

        // Row 1 (10 keys)
        let w1 = (usableW - 9 * hGap) / 10
        for (i, item) in row1.enumerated() {
            let (lbl, sup) = displayFor(item.0, sup: item.1)
            specs.append(KeySpec(
                id: "alpha:\(item.0)", label: lbl, sublabel: nil, superscript: sup,
                frame: CGRect(x: sidePad + CGFloat(i) * (w1 + hGap), y: rowY(0), width: w1, height: keyH),
                isFunctional: false, isPrimaryReturn: false, isDisabled: false
            ))
        }

        // Row 2 (9 keys)
        let inset2 = w1 * 0.5
        let w2 = (usableW - inset2 * 2 - 8 * hGap) / 9
        for (i, item) in row2.enumerated() {
            let (lbl, sup) = displayFor(item.0, sup: item.1)
            specs.append(KeySpec(
                id: "alpha:\(item.0)", label: lbl, sublabel: nil, superscript: sup,
                frame: CGRect(x: sidePad + inset2 + CGFloat(i) * (w2 + hGap), y: rowY(1), width: w2, height: keyH),
                isFunctional: false, isPrimaryReturn: false, isDisabled: false
            ))
        }

        // Row 3: Shift + 7 keys + Backspace
        let fnW = max(40, w1 * 1.32)
        let shiftLbl = (shiftState == .capsLock) ? "⇪" : "⇧"
        specs.append(KeySpec(
            id: "fn:shift", label: shiftLbl, sublabel: nil, superscript: nil,
            frame: CGRect(x: sidePad, y: rowY(2), width: fnW, height: keyH),
            isFunctional: true, isPrimaryReturn: shiftState != .off, isDisabled: false
        ))
        let midW = usableW - fnW * 2 - hGap * 2
        let w3 = (midW - 6 * hGap) / 7
        let x3Start = sidePad + fnW + hGap
        for (i, item) in row3.enumerated() {
            let (lbl, sup) = displayFor(item.0, sup: item.1)
            specs.append(KeySpec(
                id: "alpha:\(item.0)", label: lbl, sublabel: nil, superscript: sup,
                frame: CGRect(x: x3Start + CGFloat(i) * (w3 + hGap), y: rowY(2), width: w3, height: keyH),
                isFunctional: false, isPrimaryReturn: false, isDisabled: false
            ))
        }
        specs.append(KeySpec(
            id: "fn:backspace", label: "⌫", sublabel: nil, superscript: nil,
            frame: CGRect(x: w - sidePad - fnW, y: rowY(2), width: fnW, height: keyH),
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))

        // Row 4: WeChat Spec [123 (0.125)] [😊/🌐 (0.11)] [, / ， sup 。 (0.10)] [Space (0.33)] [中/英 (0.125)] [换行/确定 (0.21)]
        let weights: [CGFloat] = needsGlobeKey
            ? [0.115, 0.095, 0.095, 0.090, 0.285, 0.115, 0.205]
            : [0.125, 0.110, 0.100, 0.330, 0.125, 0.210]
        let gapsCount = CGFloat(weights.count - 1)
        let netW = usableW - gapsCount * hGap
        var curX = sidePad

        func nextFrame(_ weightIdx: Int) -> CGRect {
            let kw = netW * weights[weightIdx]
            let f = CGRect(x: curX, y: rowY(3), width: kw, height: keyH)
            curX += kw + hGap
            return f
        }

        var wi = 0
        specs.append(KeySpec(id: "fn:123", label: "123", sublabel: nil, superscript: nil,
                             frame: nextFrame(wi), isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        if needsGlobeKey {
            specs.append(KeySpec(id: "fn:globe", label: "🌐", sublabel: nil, superscript: nil,
                                 frame: nextFrame(wi), isFunctional: true, isPrimaryReturn: false, isDisabled: false))
            wi += 1
        }

        specs.append(KeySpec(id: "fn:emoji", label: "😊", sublabel: nil, superscript: nil,
                             frame: nextFrame(wi), isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        let commaMain = (isEnglish || keyboardMode == .european) ? "," : "，"
        let commaSup = (isEnglish || keyboardMode == .european) ? "." : "。"
        specs.append(KeySpec(id: "sym:\(commaMain)", label: commaMain, sublabel: nil, superscript: commaSup,
                             frame: nextFrame(wi), isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        let spaceText: String = {
            if isTrackingSpace && spaceDragged { return "◀ 滑动移动光标 ▶" }
            if isEnglish { return "English" }
            switch keyboardMode {
            case .shuangpin: return "双拼 · 空格"
            case .wubi: return "五笔 · 空格"
            case .japanese: return "日本語 · 空白"
            case .korean: return "한국어 · 간격"
            case .european: return "ÀÜÑ · Espace"
            default: return "空格"
            }
        }()
        specs.append(KeySpec(id: "fn:space", label: spaceText, sublabel: nil, superscript: "🎙",
                             frame: nextFrame(wi), isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        let langText: String = {
            switch keyboardMode {
            case .japanese: return isEnglish ? "あ/EN" : "あ/英"
            case .korean: return isEnglish ? "한/EN" : "한/英"
            case .european: return "ÀÜ/EN"
            default: return isEnglish ? "中/EN" : "中/英"
            }
        }()
        specs.append(KeySpec(id: "fn:lang", label: langText, sublabel: nil, superscript: nil,
                             frame: nextFrame(wi), isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        specs.append(KeySpec(id: "fn:return", label: enterLabel, sublabel: nil, superscript: nil,
                             frame: nextFrame(wi), isFunctional: true, isPrimaryReturn: true, isDisabled: false))
    }

    // 4. Numbers & Punctuation Layer (`123` / `#+=`)
    private func buildNumbersLayer(
        _ specs: inout [KeySpec],
        w: CGFloat,
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        more: Bool,
        enterLabel: String
    ) {
        let r1 = more ? ["【","】","｛","｝","#","%","^","*","+","="] : ["1","2","3","4","5","6","7","8","9","0"]
        let r2 = more ? ["_","\\","|","～","<",">","€","£","¥","•"]
                      : (isEnglish ? ["-","/",":",";","(",")","$","&","@","\""]
                                   : ["—","/","：","；","（","）","¥","@","“","”"])
        let r3 = more ? ["《","》","「","」","±","×","÷"]
                      : (isEnglish ? [".",",","?","!","'","#","*"]
                                   : ["。","，","、","？","！","…","·"])

        let w10 = (usableW - 9 * hGap) / 10
        for (i, s) in r1.enumerated() {
            specs.append(KeySpec(id: "sym:\(s)", label: s, sublabel: nil, superscript: nil,
                                 frame: CGRect(x: sidePad + CGFloat(i) * (w10 + hGap), y: rowY(0), width: w10, height: keyH),
                                 isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        }
        for (i, s) in r2.enumerated() {
            specs.append(KeySpec(id: "sym:\(s)", label: s, sublabel: nil, superscript: nil,
                                 frame: CGRect(x: sidePad + CGFloat(i) * (w10 + hGap), y: rowY(1), width: w10, height: keyH),
                                 isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        }

        let fnW = max(42, w10 * 1.32)
        specs.append(KeySpec(id: "fn:moreSym", label: more ? "123" : "#+=", sublabel: nil, superscript: nil,
                             frame: CGRect(x: sidePad, y: rowY(2), width: fnW, height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        let midW = usableW - fnW * 2 - hGap * 2
        let w7 = (midW - 6 * hGap) / 7
        let x3Start = sidePad + fnW + hGap
        for (i, s) in r3.enumerated() {
            specs.append(KeySpec(id: "sym:\(s)", label: s, sublabel: nil, superscript: nil,
                                 frame: CGRect(x: x3Start + CGFloat(i) * (w7 + hGap), y: rowY(2), width: w7, height: keyH),
                                 isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        }
        specs.append(KeySpec(id: "fn:backspace", label: "⌫", sublabel: nil, superscript: nil,
                             frame: CGRect(x: w - sidePad - fnW, y: rowY(2), width: fnW, height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))

        // Row 4: [返回] [更多符号] [空格] [换行]
        let wBack: CGFloat = 56
        let wSym: CGFloat = 58
        let wRet: CGFloat = 72
        let wSp = max(60, usableW - wBack - wSym - wRet - hGap * 3)
        var cx = sidePad
        specs.append(KeySpec(id: "fn:123", label: "返回", sublabel: nil, superscript: nil,
                             frame: CGRect(x: cx, y: rowY(3), width: wBack, height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        cx += wBack + hGap
        specs.append(KeySpec(id: "fn:symbols", label: "更多", sublabel: nil, superscript: nil,
                             frame: CGRect(x: cx, y: rowY(3), width: wSym, height: keyH),
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        cx += wSym + hGap
        specs.append(KeySpec(id: "fn:space", label: "空格", sublabel: nil, superscript: nil,
                             frame: CGRect(x: cx, y: rowY(3), width: wSp, height: keyH),
                             isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        cx += wSp + hGap
        specs.append(KeySpec(id: "fn:return", label: enterLabel, sublabel: nil, superscript: nil,
                             frame: CGRect(x: cx, y: rowY(3), width: wRet, height: keyH),
                             isFunctional: true, isPrimaryReturn: true, isDisabled: false))
    }

    // MARK: - CoreGraphics Crisp 60fps Keycap Rendering
    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(ClickTypePalette.keyboardBackground(dark: isDark).cgColor)
        ctx.fill(bounds)

        let mutedColor = ClickTypePalette.mutedForeground(dark: isDark)

        for spec in keySpecs {
            let isPressed = (spec.id == activeKeyID && !spec.isDisabled)
            let drawFrame = isPressed ? spec.frame.insetBy(dx: 0.8, dy: 0.8) : spec.frame
            let path = UIBezierPath(roundedRect: drawFrame, cornerRadius: 6.5)

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: 1),
                blur: 0,
                color: UIColor(white: 0, alpha: isDark ? 0.45 : 0.16).cgColor
            )
            let fill: UIColor = {
                if spec.isPrimaryReturn {
                    return ClickTypePalette.returnKeyBackground(dark: isDark)
                } else if spec.isFunctional {
                    return ClickTypePalette.funcKeyBackground(dark: isDark)
                } else if isPressed {
                    return ClickTypePalette.funcKeyBackground(dark: isDark)
                } else {
                    return ClickTypePalette.letterKeyBackground(dark: isDark)
                }
            }()
            ctx.setFillColor(fill.cgColor)
            path.fill()
            ctx.restoreGState()

            // Superscript (top-right on 26-key, top-left digit on T9, subtle mic on space)
            if let sup = spec.superscript, !sup.isEmpty {
                let isT9Cell = spec.id.hasPrefix("t9:")
                let supFont = UIFont.systemFont(ofSize: spec.id == "fn:space" ? 10 : 9.5, weight: .regular)
                let supAttrs: [NSAttributedString.Key: Any] = [
                    .font: supFont,
                    .foregroundColor: mutedColor
                ]
                let supSize = (sup as NSString).size(withAttributes: supAttrs)
                let supPt: CGPoint
                if isT9Cell {
                    supPt = CGPoint(x: drawFrame.minX + 5, y: drawFrame.minY + 3)
                } else if spec.id == "fn:space" {
                    supPt = CGPoint(x: drawFrame.maxX - supSize.width - 6, y: drawFrame.midY - supSize.height / 2)
                } else {
                    supPt = CGPoint(x: drawFrame.maxX - supSize.width - 3.5, y: drawFrame.minY + 2)
                }
                (sup as NSString).draw(at: supPt, withAttributes: supAttrs)
            }

            // Main Label
            let fg: UIColor = {
                if spec.isDisabled {
                    return mutedColor.withAlphaComponent(0.45)
                } else if spec.isPrimaryReturn {
                    return ClickTypePalette.returnKeyForeground(dark: isDark)
                } else if spec.id == "fn:space" {
                    return mutedColor
                } else {
                    return ClickTypePalette.keyForeground(dark: isDark)
                }
            }()

            let fontSize: CGFloat = {
                if spec.id.hasPrefix("alpha:") { return 18.5 }
                if spec.id.hasPrefix("t9:") { return 15.5 }
                if spec.id.hasPrefix("stk:") { return 18 }
                if spec.isFunctional || spec.id == "fn:space" || spec.id == "fn:lang" { return 13.5 }
                return 16.5
            }()
            let weight: UIFont.Weight = (spec.isPrimaryReturn || spec.id.hasPrefix("t9:")) ? .medium : .regular
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: weight),
                .foregroundColor: fg
            ]
            let size = (spec.label as NSString).size(withAttributes: attrs)
            let yOffset: CGFloat = (spec.sublabel != nil) ? -5 : (spec.superscript != nil && spec.id.hasPrefix("alpha:") ? 2 : 0)
            let textPt = CGPoint(
                x: drawFrame.midX - size.width / 2,
                y: drawFrame.midY - size.height / 2 + yOffset
            )
            (spec.label as NSString).draw(at: textPt, withAttributes: attrs)

            if let sub = spec.sublabel {
                let subAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 9.5, weight: .regular),
                    .foregroundColor: mutedColor
                ]
                let subSize = (sub as NSString).size(withAttributes: subAttrs)
                let subPt = CGPoint(x: drawFrame.midX - subSize.width / 2, y: drawFrame.maxY - subSize.height - 3)
                (sub as NSString).draw(at: subPt, withAttributes: subAttrs)
            }
        }
    }

    // MARK: - Touch Handling (Popout Bubble + Swipe-Down Superscript + Long-Press Space Voice + Safe Backspace)
    private func showMagnifier(for spec: KeySpec, text: String) {
        bubbleHideWorkItem?.cancel()
        mountBubbleToHost()
        let host = calloutBubble.superview ?? self
        let frameInHost = self.convert(spec.frame, to: host)
        let bw = max(46, frameInHost.width + 12)
        let bh: CGFloat = 52
        let bx = max(4, min(host.bounds.width - bw - 4, frameInHost.midX - bw / 2))
        let by = frameInHost.minY - bh - 4
        calloutBubble.text = text
        calloutBubble.frame = CGRect(x: bx, y: by, width: bw, height: bh)
        calloutBubble.isHidden = false
        host.bringSubviewToFront(calloutBubble)
    }

    private func hideMagnifierAfterDelay(_ delay: TimeInterval = 0.08) {
        bubbleHideWorkItem?.cancel()
        if delay <= 0 {
            calloutBubble.isHidden = true
            return
        }
        let item = DispatchWorkItem { [weak self] in
            self?.calloutBubble.isHidden = true
        }
        bubbleHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawerContainer.isHidden, let t = touches.first else { return }
        let pt = t.location(in: self)
        // Ignore touches landing inside T9 left scroll card or Handwriting pad
        if !t9LeftCard.isHidden && t9LeftCard.frame.contains(pt) { return }
        if !handwritingView.isHidden && handwritingView.frame.contains(pt) { return }

        guard let spec = hitTestKey(at: pt), !spec.isDisabled else { return }

        activeKeyID = spec.id
        touchBeganKeyID = spec.id
        touchStartPt = pt
        isSwipingSuperscript = false
        didTriggerLongPress = false

        if ClickTypePreferences.shared.hapticEnabled {
            haptic.impactOccurred()
        }

        if spec.id.hasPrefix("alpha:") || (spec.id.hasPrefix("sym:") && spec.frame.minY < bounds.height * 0.72) {
            showMagnifier(for: spec, text: spec.label)
        }

        if spec.id == "fn:backspace" {
            onKeyAction?(.backspace)
            startBackspaceRepeat()
        } else if spec.id == "fn:space" {
            isTrackingSpace = true
            spaceDragged = false
            spaceStartX = pt.x
            spaceLastStepX = pt.x
            startLongPressTimer { [weak self] in
                guard let self, self.isTrackingSpace, !self.spaceDragged else { return }
                self.didTriggerLongPress = true
                if ClickTypePreferences.shared.hapticEnabled {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                self.resetTouchState()
                self.onKeyAction?(.longPressVoice)
            }
        } else if spec.id.hasPrefix("alpha:") {
            startLongPressTimer { [weak self] in
                guard let self, let curID = self.activeKeyID,
                      let curSpec = self.keySpecs.first(where: { $0.id == curID }) else { return }
                // Long press on letter commits superscript or primary accented variant
                if (self.keyboardMode == .european || self.isEnglish),
                   let ch = curID.dropFirst(6).first,
                   let acc = ClickTypeEuropeanAccents.variants[ch]?.first {
                    let out = (self.shiftState != .off) ? acc.uppercased() : acc
                    self.didTriggerLongPress = true
                    self.showMagnifier(for: curSpec, text: out)
                    self.onKeyAction?(.symbol(out, autoReturnPrimary: false))
                } else if let sup = curSpec.superscript, !sup.isEmpty {
                    self.didTriggerLongPress = true
                    self.showMagnifier(for: curSpec, text: sup)
                    self.onKeyAction?(.symbol(sup, autoReturnPrimary: false))
                }
            }
        }
        setNeedsDisplay()
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawerContainer.isHidden, let t = touches.first, touchBeganKeyID != nil else { return }
        let pt = t.location(in: self)

        if touchBeganKeyID == "fn:backspace" {
            return
        }

        if isTrackingSpace {
            if !spaceDragged && abs(pt.x - spaceStartX) >= 7 {
                spaceDragged = true
                stopLongPressTimer()
                rebuildKeySpec()
                setNeedsDisplay()
            }
            if spaceDragged {
                let stepPx: CGFloat = 9.0
                let steps = Int((pt.x - spaceLastStepX) / stepPx)
                if steps != 0 {
                    onKeyAction?(.moveCursor(offset: steps))
                    spaceLastStepX += CGFloat(steps) * stepPx
                }
            }
            return
        }

        if didTriggerLongPress { return }

        // Detect swipe-down (`dy >= 18pt`) for superscript symbol input on 26-key letters & comma key
        if let curID = activeKeyID,
           let curSpec = keySpecs.first(where: { $0.id == curID }),
           let sup = curSpec.superscript, !sup.isEmpty,
           (curID.hasPrefix("alpha:") || curID.hasPrefix("sym:")) {
            let dy = pt.y - touchStartPt.y
            let dx = abs(pt.x - touchStartPt.x)
            if dy >= 18 && dy > dx {
                if !isSwipingSuperscript {
                    isSwipingSuperscript = true
                    stopLongPressTimer()
                    showMagnifier(for: curSpec, text: sup)
                }
                return
            } else if isSwipingSuperscript && dy < 12 {
                isSwipingSuperscript = false
                showMagnifier(for: curSpec, text: curSpec.label)
            }
        }

        // Smoothly follow finger if sliding horizontally onto an adjacent key
        if !isSwipingSuperscript, let hovered = hitTestKey(at: pt), !hovered.isDisabled, hovered.id != activeKeyID, hovered.id != "fn:backspace" {
            activeKeyID = hovered.id
            touchStartPt = pt
            stopLongPressTimer()
            if hovered.id.hasPrefix("alpha:") || (hovered.id.hasPrefix("sym:") && hovered.frame.minY < bounds.height * 0.72) {
                showMagnifier(for: hovered, text: hovered.label)
            } else {
                hideMagnifierAfterDelay(0)
            }
            setNeedsDisplay()
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopBackspaceRepeat()
        stopLongPressTimer()
        hideMagnifierAfterDelay(0.08)

        guard drawerContainer.isHidden, let t = touches.first, let beganID = touchBeganKeyID else {
            resetTouchState()
            return
        }

        if beganID == "fn:backspace" || didTriggerLongPress {
            resetTouchState()
            return
        }

        if isTrackingSpace {
            let wasDragged = spaceDragged
            resetTouchState()
            if !wasDragged {
                onKeyAction?(.space)
            }
            return
        }

        let pt = t.location(in: self)
        let swipedSup = isSwipingSuperscript
        let currentActiveID = activeKeyID
        let spec = (swipedSup ? nil : hitTestKey(at: pt))
            ?? keySpecs.first(where: { $0.id == currentActiveID })
        resetTouchState()

        guard let spec, !spec.isDisabled, spec.id != "fn:backspace" else { return }

        if swipedSup, let sup = spec.superscript, !sup.isEmpty {
            onKeyAction?(.symbol(sup, autoReturnPrimary: false))
            return
        }

        if spec.id.hasPrefix("alpha:"), let ch = spec.id.dropFirst(6).first {
            let sidePad: CGFloat = 5
            let alphaPlaneH = max(1, bounds.height * 0.73)
            let normX = Float(max(0, min(1, (pt.x - sidePad) / max(1, bounds.width - sidePad * 2))))
            let normY = Float(max(0, min(1, (pt.y - 5) / alphaPlaneH)))
            let keyW = Float(spec.frame.width / max(1, bounds.width - sidePad * 2))
            onKeyAction?(.letter(ch, normX: normX, normY: normY, keyW: keyW, keyH: 0.333))
        } else if spec.id.hasPrefix("t9:"), let d = spec.id.dropFirst(3).first {
            onKeyAction?(.t9Digit(d))
        } else if spec.id.hasPrefix("stk:"), let s = spec.id.dropFirst(4).first {
            onKeyAction?(.strokeKey(s))
        } else if spec.id.hasPrefix("sym:") {
            let sym = String(spec.id.dropFirst(4))
            let isDigit = sym.count == 1 && ("0"..."9").contains(sym)
            let isPrimaryLayer = (layerMode == .primary)
            onKeyAction?(.symbol(sym, autoReturnPrimary: !isDigit && !isPrimaryLayer))
        } else {
            switch spec.id {
            case "fn:shift": onKeyAction?(.shift)
            case "fn:retype": onKeyAction?(.retype)
            case "fn:123": onKeyAction?(.toggle123)
            case "fn:moreSym": onKeyAction?(.toggleMoreSymbols)
            case "fn:emoji": onKeyAction?(.openEmojiPanel)
            case "fn:symbols": onKeyAction?(.openSymbolsPanel)
            case "fn:kbSelect": onKeyAction?(.openKeyboardSelector)
            case "fn:lang": onKeyAction?(.toggleLanguage)
            case "fn:globe": onKeyAction?(.nextSystemKeyboard)
            case "fn:return": onKeyAction?(.returnKey)
            default: break
            }
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopBackspaceRepeat()
        stopLongPressTimer()
        hideMagnifierAfterDelay(0)
        resetTouchState()
    }

    private func resetTouchState() {
        activeKeyID = nil
        touchBeganKeyID = nil
        isSwipingSuperscript = false
        didTriggerLongPress = false
        isTrackingSpace = false
        spaceDragged = false
        rebuildKeySpec()
        setNeedsDisplay()
    }

    private func hitTestKey(at pt: CGPoint) -> KeySpec? {
        if let exact = keySpecs.first(where: { $0.frame.insetBy(dx: -2.5, dy: -3.0).contains(pt) }) {
            return exact
        }
        return nil
    }

    private func startLongPressTimer(_ block: @escaping () -> Void) {
        stopLongPressTimer()
        longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { _ in
            Task { @MainActor in block() }
        }
    }

    private func stopLongPressTimer() {
        longPressTimer?.invalidate()
        longPressTimer = nil
    }

    private func startBackspaceRepeat() {
        stopBackspaceRepeat()
        backspaceTicks = 0
        backspaceDelayTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleNextBackspaceTick()
            }
        }
    }

    private func scheduleNextBackspaceTick() {
        let interval: TimeInterval = backspaceTicks > 10 ? 0.032 : 0.060
        backspaceRepeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.backspaceTicks += 1
                if ClickTypePreferences.shared.hapticEnabled && self.backspaceTicks % 3 == 0 {
                    self.haptic.impactOccurred(intensity: 0.55)
                }
                self.onKeyAction?(.backspace)
                self.scheduleNextBackspaceTick()
            }
        }
    }

    private func stopBackspaceRepeat() {
        backspaceDelayTimer?.invalidate()
        backspaceDelayTimer = nil
        backspaceRepeatTimer?.invalidate()
        backspaceRepeatTimer = nil
        backspaceTicks = 0
    }
}

// MARK: - 60fps Smooth Handwriting Ink Pad (`手写键盘`)
@MainActor
private final class HandwritingPadCanvas: UIView {
    var onStrokesUpdated: (([[CGPoint]]) -> Void)?
    var showLookupHint: Bool = false { didSet { setNeedsDisplay() } }

    private(set) var strokes: [[CGPoint]] = []
    private var currentStroke: [CGPoint] = []
    private var isDark: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyTheme(dark: Bool) {
        self.isDark = dark
        backgroundColor = ClickTypePalette.letterKeyBackground(dark: dark)
        setNeedsDisplay()
    }

    func clearAll(notify: Bool) {
        strokes.removeAll()
        currentStroke.removeAll()
        setNeedsDisplay()
        if notify {
            onStrokesUpdated?(strokes)
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let bg = ClickTypePalette.letterKeyBackground(dark: isDark)
        ctx.setFillColor(bg.cgColor)
        ctx.fill(bounds)

        // Subtle Mi-zi-ge / cross guide
        let guideColor = ClickTypePalette.divider(dark: isDark)
        ctx.saveGState()
        ctx.setStrokeColor(guideColor.cgColor)
        ctx.setLineWidth(1.0)
        ctx.setLineDash(phase: 0, lengths: [4, 4])
        ctx.move(to: CGPoint(x: bounds.midX, y: 8))
        ctx.addLine(to: CGPoint(x: bounds.midX, y: bounds.height - 8))
        ctx.move(to: CGPoint(x: 8, y: bounds.midY))
        ctx.addLine(to: CGPoint(x: bounds.width - 8, y: bounds.midY))
        ctx.strokePath()
        ctx.restoreGState()

        if strokes.isEmpty && currentStroke.isEmpty {
            let hint = showLookupHint ? "手写找字 · 候选附带拼音读音" : "在此区域手写汉字"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .regular),
                .foregroundColor: ClickTypePalette.mutedForeground(dark: isDark).withAlphaComponent(0.6)
            ]
            let sz = (hint as NSString).size(withAttributes: attrs)
            (hint as NSString).draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
        }

        // Draw smooth ink strokes
        ctx.saveGState()
        ctx.setStrokeColor(ClickTypePalette.keyForeground(dark: isDark).cgColor)
        ctx.setLineWidth(4.2)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        for stk in strokes + (currentStroke.isEmpty ? [] : [currentStroke]) {
            guard let first = stk.first else { continue }
            ctx.beginPath()
            ctx.move(to: first)
            if stk.count == 1 {
                ctx.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
            } else {
                for i in 1..<stk.count {
                    let prev = stk[i - 1]
                    let cur = stk[i]
                    let mid = CGPoint(x: (prev.x + cur.x) * 0.5, y: (prev.y + cur.y) * 0.5)
                    ctx.addQuadCurve(to: mid, control: prev)
                }
                if let last = stk.last {
                    ctx.addLine(to: last)
                }
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pt = touches.first?.location(in: self) else { return }
        currentStroke = [pt]
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pt = touches.first?.location(in: self) else { return }
        if let last = currentStroke.last, hypot(pt.x - last.x, pt.y - last.y) < 2.0 {
            return
        }
        currentStroke.append(pt)
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let pt = touches.first?.location(in: self) {
            currentStroke.append(pt)
        }
        if !currentStroke.isEmpty {
            strokes.append(currentStroke)
            currentStroke.removeAll()
            setNeedsDisplay()
            onStrokesUpdated?(strokes)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        currentStroke.removeAll()
        setNeedsDisplay()
    }
}

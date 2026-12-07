import UIKit

/// 原生高性能多键盘画布：
/// - 全键无中文极简图标/字母设计（SF Symbols 矢量功能键 + 双重字重 CN/EN + 纯净空格键 + 纯笔画符号）
/// - 等宽对齐 26 键人体工学布局、对称宽触控区九宫格、无死区 Voronoi 命中回退与双拇指极速连击不吞字（N-Key Rollover）
/// - 接入 `ClickTypeHaptics` 零延迟 `.rigid` 刚性微动触觉引擎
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

    public enum ReturnIconKind: Equatable {
        case returnArrow
        case send
        case search
        case go
        case done

        var sfSymbolName: String {
            switch self {
            case .returnArrow: return "return"
            case .send: return "paperplane.fill"
            case .search: return "magnifyingglass"
            case .go: return "arrow.right"
            case .done: return "checkmark"
            }
        }
    }

    public enum KeyAction {
        case letter(Character, normX: Float, normY: Float, keyW: Float, keyH: Float)
        case t9Digit(Character)          // '1'..'9'
        case strokeKey(Character)        // '1'..'5' or '*'
        case symbol(String, autoReturnPrimary: Bool)
        case shift
        case backspace
        case retype
        case toggle123
        case toggleMoreSymbols
        case openEmojiPanel
        case openSymbolsPanel
        case openKeyboardSelector
        case toggleLanguage
        case nextSystemKeyboard
        case space
        case longPressVoice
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
    public var returnIconKind: ReturnIconKind = .returnArrow {
        didSet { rebuildKeySpec(); setNeedsDisplay() }
    }
    public var handwritingLookupMode: Bool = false {
        didSet { handwritingView.showLookupHint = handwritingLookupMode }
    }

    private struct KeySpec {
        let id: String
        let label: String
        let systemIcon: String?
        let dualLang: (active: String, inactive: String)?
        let superscript: String?
        let showMicBadge: Bool
        let frame: CGRect
        let cornerRadius: CGFloat
        let isFunctional: Bool
        let isPrimaryReturn: Bool
        let isDisabled: Bool
    }

    private var keySpecs: [KeySpec] = []
    private weak var activeTouch: UITouch?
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

    // Unclipped Popout Magnifier Bubble
    private let calloutBubble = UILabel()
    private var bubbleHideWorkItem: DispatchWorkItem?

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

    // Candidate Grid Drawer (Zero Chinese labels on controls)
    private let drawerContainer = UIView()
    private let filterSeg = UISegmentedControl(items: ["ALL", "1", "2+"])
    private let drawerBackspaceBtn = UIButton(type: .system)
    private let collapseBtn = UIButton(type: .system)
    private let drawerScroll = UIScrollView()
    private var drawerCandidates: [ClickTypeCandidate] = []

    // Auto-return punctuation set on `123` / `#+=` layer (numeric connectors like `.`, `-`, `/`, `:` stay on 123)
    private static let sentenceAutoReturnSymbols: Set<String> = [
        "，", "。", "？", "！", "、", "；", "…", ",", "?", "!", ";"
    ]

    public override init(frame: CGRect) {
        super.init(frame: frame)
        self.contentMode = .redraw
        // 开启多点触控以支持双拇指重叠交替连击（N-Key Rollover），彻底消除高速打字吞键
        self.isMultipleTouchEnabled = true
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
        t9LeftCard.layer.cornerRadius = 8
        t9LeftCard.clipsToBounds = true
        addSubview(t9LeftCard)

        t9LeftScroll.showsVerticalScrollIndicator = false
        t9LeftScroll.alwaysBounceVertical = true
        t9LeftCard.addSubview(t9LeftScroll)
    }

    private func setupHandwritingPad() {
        handwritingView.layer.cornerRadius = 9
        handwritingView.isHidden = true
        handwritingView.onStrokesUpdated = { [weak self] strokes in
            self?.onHandwritingStrokesChanged?(strokes)
        }
        addSubview(handwritingView)
    }

    private func setupCalloutBubble() {
        calloutBubble.font = .systemFont(ofSize: 25, weight: .semibold)
        calloutBubble.textAlignment = .center
        calloutBubble.layer.cornerRadius = 9
        calloutBubble.layer.masksToBounds = false
        calloutBubble.layer.borderWidth = 0.5
        calloutBubble.layer.shadowColor = UIColor.black.cgColor
        calloutBubble.layer.shadowOpacity = 0.18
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

        let symCfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        drawerBackspaceBtn.setImage(UIImage(systemName: "delete.left", withConfiguration: symCfg), for: .normal)
        drawerBackspaceBtn.layer.cornerRadius = 7
        drawerBackspaceBtn.addTarget(self, action: #selector(handleDrawerBackspaceDown), for: .touchDown)
        drawerBackspaceBtn.addTarget(self, action: #selector(handleDrawerBackspaceUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        drawerContainer.addSubview(drawerBackspaceBtn)

        collapseBtn.setImage(UIImage(systemName: "chevron.up", withConfiguration: symCfg), for: .normal)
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
        let fg = ClickTypePalette.keyForeground(dark: dark)
        backgroundColor = bg
        drawerContainer.backgroundColor = bg
        t9LeftCard.backgroundColor = ClickTypePalette.funcKeyBackground(dark: dark)
        handwritingView.applyTheme(dark: dark)

        drawerBackspaceBtn.backgroundColor = ClickTypePalette.funcKeyBackground(dark: dark)
        drawerBackspaceBtn.tintColor = fg
        collapseBtn.backgroundColor = ClickTypePalette.funcKeyBackground(dark: dark)
        collapseBtn.tintColor = fg

        calloutBubble.backgroundColor = ClickTypePalette.popupBackground(dark: dark)
        calloutBubble.textColor = fg
        calloutBubble.layer.borderColor = ClickTypePalette.keyBorder(dark: dark).cgColor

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
        filterSeg.frame = CGRect(x: 8, y: 5, width: 152, height: 28)
        collapseBtn.frame = CGRect(x: bounds.width - 54, y: 5, width: 46, height: 28)
        drawerBackspaceBtn.frame = CGRect(x: collapseBtn.frame.minX - 52, y: 5, width: 46, height: 28)
        drawerScroll.frame = CGRect(x: 8, y: 39, width: max(0, bounds.width - 16), height: max(0, bounds.height - 43))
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
                btn.frame = CGRect(x: 2.5, y: CGFloat(idx) * slotH + 1.5, width: t9LeftCard.bounds.width - 5, height: slotH - 3)
                btn.setTitle(syll, for: .normal)
                let active = (idx == t9SelectedIndex)
                btn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: active ? .semibold : .regular)
                btn.layer.cornerRadius = 6.5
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
                btn.frame = CGRect(x: 2.5, y: CGFloat(idx) * slotH + 1.5, width: t9LeftCard.bounds.width - 5, height: slotH - 3)
                btn.setTitle(punct, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 16.5, weight: .regular)
                btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
                btn.addTarget(self, action: #selector(handleLeftPunctTap(_:)), for: .touchUpInside)
                t9LeftScroll.addSubview(btn)
            }
            t9LeftScroll.contentSize = CGSize(width: t9LeftCard.bounds.width, height: CGFloat(idlePunctuations.count) * slotH)
        }
    }

    @objc private func handleT9SyllableTap(_ sender: UIButton) {
        ClickTypeHaptics.shared.selectionTick()
        onSelectT9Syllable?(sender.tag)
    }

    @objc private func handleLeftPunctTap(_ sender: UIButton) {
        guard let sym = sender.title(for: .normal), !sym.isEmpty else { return }
        ClickTypeHaptics.shared.keyTap()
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
            btn.layer.cornerRadius = 7.5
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

    @objc private func handleFilterChanged() {
        ClickTypeHaptics.shared.selectionTick()
        reloadDrawerGrid()
    }

    @objc private func handleCollapseTap() {
        ClickTypeHaptics.shared.functionTap()
        onCloseDrawer?()
    }

    @objc private func handleDrawerCandTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < drawerCandidates.count else { return }
        onSelectGridCandidate?(idx, drawerCandidates[idx])
    }

    @objc private func handleDrawerBackspaceDown() {
        ClickTypeHaptics.shared.functionTap()
        onKeyAction?(.backspace)
        startBackspaceRepeat()
    }

    @objc private func handleDrawerBackspaceUp() {
        stopBackspaceRepeat()
    }

    // MARK: - Proportional Ergonomic Key Layout Builder (Uniform Key Widths & Zero Chinese on Keys)
    private func rebuildKeySpec() {
        let w = bounds.width
        let h = bounds.height
        guard w > 60, h > 80 else { return }

        var specs: [KeySpec] = []
        let isCompactH = (h < 190)
        let sidePad: CGFloat = 3.5
        let topPad: CGFloat = isCompactH ? 4.0 : 6.0
        let bottomPad: CGFloat = isCompactH ? 4.0 : 5.0
        let hGap: CGFloat = 6.0
        let vGap: CGFloat = isCompactH ? 5.5 : min(9.0, max(7.0, h * 0.037))
        let usableW = w - sidePad * 2
        let usableH = h - topPad - bottomPad
        let keyH = (usableH - vGap * 3) / 4.0

        func rowY(_ r: Int) -> CGFloat {
            topPad + CGFloat(r) * (keyH + vGap)
        }

        let confirmComposing = (isComposing || (usesHandwritingCanvas && hasHandwritingStrokes))
            && (usesFiveColumnGrid || usesHandwritingCanvas || keyboardMode == .korean || keyboardMode == .japanese)
        let returnSymbol = confirmComposing ? "checkmark" : returnIconKind.sfSymbolName

        switch layerMode {
        case .numbers(let more):
            buildNumbersLayer(&specs, w: w, sidePad: sidePad, usableW: usableW, hGap: hGap, keyH: keyH, rowY: rowY, more: more, returnSymbol: returnSymbol)

        case .primary:
            if usesFiveColumnGrid {
                buildFiveColumnGrid(&specs, sidePad: sidePad, usableW: usableW, hGap: hGap, vGap: vGap, keyH: keyH, rowY: rowY, returnSymbol: returnSymbol)
            } else if usesHandwritingCanvas {
                buildHandwritingLayout(&specs, sidePad: sidePad, usableW: usableW, hGap: hGap, vGap: vGap, keyH: keyH, rowY: rowY, returnSymbol: returnSymbol)
            } else {
                buildQwerty26Layout(&specs, w: w, sidePad: sidePad, usableW: usableW, hGap: hGap, keyH: keyH, rowY: rowY, returnSymbol: returnSymbol)
            }
        }

        self.keySpecs = specs
    }

    private func currentLanguagePairLabel() -> (active: String, inactive: String) {
        switch keyboardMode {
        case .japanese:
            return isEnglish ? ("EN", "/JA") : ("JA", "/EN")
        case .korean:
            return isEnglish ? ("EN", "/KO") : ("KO", "/EN")
        case .european:
            return isEnglish ? ("EN", "/EU") : ("EU", "/EN")
        default:
            return isEnglish ? ("EN", "/CN") : ("CN", "/EN")
        }
    }

    // 1. Symmetric Ergonomic 5-Column Grid (`t9_pinyin` & `stroke`, weights [0.152, 0.232, 0.232, 0.232, 0.152])
    private func buildFiveColumnGrid(
        _ specs: inout [KeySpec],
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        vGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        returnSymbol: String
    ) {
        let totalColsW = usableW - hGap * 4
        let weights: [CGFloat] = [0.152, 0.232, 0.232, 0.232, 0.152]
        var colX: [CGFloat] = []
        var colW: [CGFloat] = []
        var cx = sidePad
        for wt in weights {
            let cw = totalColsW * wt
            colX.append(cx)
            colW.append(cw)
            cx += cw + hGap
        }
        let rCorner: CGFloat = 8.0

        // Left Column: Top 3-row punctuation/syllable strip + Row 4 `#+=`
        let stripH = keyH * 3 + vGap * 2
        t9LeftCard.frame = CGRect(x: colX[0], y: rowY(0), width: colW[0], height: stripH)
        specs.append(KeySpec(
            id: "fn:symbols", label: "#+=", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[0], y: rowY(3), width: colW[0], height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))

        if keyboardMode == .t9Pinyin {
            let t9Cells: [[(digit: String, main: String, sup: String)]] = [
                [("1", isComposing ? "'" : "@#", "1"), ("2", "ABC", "2"), ("3", "DEF", "3")],
                [("4", "GHI", "4"), ("5", "JKL", "5"), ("6", "MNO", "6")],
                [("7", "PQRS", "7"), ("8", "TUV", "8"), ("9", "WXYZ", "9")]
            ]
            for r in 0..<3 {
                for c in 0..<3 {
                    let cell = t9Cells[r][c]
                    specs.append(KeySpec(
                        id: "t9:\(cell.digit)", label: cell.main, systemIcon: nil, dualLang: nil, superscript: cell.sup, showMicBadge: false,
                        frame: CGRect(x: colX[c + 1], y: rowY(r), width: colW[c + 1], height: keyH), cornerRadius: rCorner,
                        isFunctional: false, isPrimaryReturn: false, isDisabled: false
                    ))
                }
            }
        } else {
            // Pure Unicode CJK Stroke block primitives (U+31D0..U+31D5) — zero Chinese characters on keys
            let strokeCells: [[(id: String, main: String)]] = [
                [("stk:1", "㇐"), ("stk:2", "㇑"), ("stk:3", "㇒")],
                [("stk:4", "㇔"), ("stk:5", "㇕"), ("stk:*", "＊")],
                [("sym:，", "，"), ("sym:。", "。"), ("sym:？", "？")]
            ]
            for r in 0..<3 {
                for c in 0..<3 {
                    let cell = strokeCells[r][c]
                    specs.append(KeySpec(
                        id: cell.id, label: cell.main, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                        frame: CGRect(x: colX[c + 1], y: rowY(r), width: colW[c + 1], height: keyH), cornerRadius: rCorner,
                        isFunctional: false, isPrimaryReturn: false, isDisabled: false
                    ))
                }
            }
        }

        // Center Row 4: [123] [Clean Spacebar] [CN/EN]
        specs.append(KeySpec(
            id: "fn:123", label: "123", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[1], y: rowY(3), width: colW[1], height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))
        let spaceText = (isTrackingSpace && spaceDragged) ? "‹   ›" : ""
        specs.append(KeySpec(
            id: "fn:space", label: spaceText, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: !(isTrackingSpace && spaceDragged),
            frame: CGRect(x: colX[2], y: rowY(3), width: colW[2], height: keyH), cornerRadius: rCorner,
            isFunctional: false, isPrimaryReturn: false, isDisabled: false
        ))
        specs.append(KeySpec(
            id: "fn:lang", label: "", systemIcon: nil, dualLang: currentLanguagePairLabel(), superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[3], y: rowY(3), width: colW[3], height: keyH), cornerRadius: rCorner,
            isFunctional: false, isPrimaryReturn: false, isDisabled: false
        ))

        // Right Column: Row 0 Delete, Row 1 Reset, Row 2 Emoji, Row 3 Return
        specs.append(KeySpec(
            id: "fn:backspace", label: "", systemIcon: "delete.left", dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[4], y: rowY(0), width: colW[4], height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))
        specs.append(KeySpec(
            id: "fn:retype", label: "", systemIcon: "arrow.counterclockwise", dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[4], y: rowY(1), width: colW[4], height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: false, isDisabled: !isComposing
        ))
        specs.append(KeySpec(
            id: "fn:emoji", label: "", systemIcon: "face.smiling", dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[4], y: rowY(2), width: colW[4], height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))
        specs.append(KeySpec(
            id: "fn:return", label: "", systemIcon: returnSymbol, dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: colX[4], y: rowY(3), width: colW[4], height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: true, isDisabled: false
        ))
    }

    // 2. Handwriting Layout (Zero Chinese on keys)
    private func buildHandwritingLayout(
        _ specs: inout [KeySpec],
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        vGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        returnSymbol: String
    ) {
        let totalColsW = usableW - hGap * 4
        let weights: [CGFloat] = [0.152, 0.232, 0.232, 0.232, 0.152]
        var colX: [CGFloat] = []
        var colW: [CGFloat] = []
        var cx = sidePad
        for wt in weights {
            let cw = totalColsW * wt
            colX.append(cx)
            colW.append(cw)
            cx += cw + hGap
        }
        let rCorner: CGFloat = 8.0

        let stripH = keyH * 3 + vGap * 2
        t9LeftCard.frame = CGRect(x: colX[0], y: rowY(0), width: colW[0], height: stripH)
        let padW = colW[1] + colW[2] + colW[3] + hGap * 2
        handwritingView.frame = CGRect(x: colX[1], y: rowY(0), width: padW, height: stripH)

        specs.append(KeySpec(id: "fn:symbols", label: "#+=", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[0], y: rowY(3), width: colW[0], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:123", label: "123", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[1], y: rowY(3), width: colW[1], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        let spaceText = (isTrackingSpace && spaceDragged) ? "‹   ›" : ""
        specs.append(KeySpec(id: "fn:space", label: spaceText, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: !(isTrackingSpace && spaceDragged),
                             frame: CGRect(x: colX[2], y: rowY(3), width: colW[2], height: keyH), cornerRadius: rCorner,
                             isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:kbSelect", label: "", systemIcon: "keyboard", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[3], y: rowY(3), width: colW[3], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))

        specs.append(KeySpec(id: "fn:backspace", label: "", systemIcon: "delete.left", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[4], y: rowY(0), width: colW[4], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:retype", label: "", systemIcon: "arrow.counterclockwise", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[4], y: rowY(1), width: colW[4], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: !hasHandwritingStrokes))
        specs.append(KeySpec(id: "fn:emoji", label: "", systemIcon: "face.smiling", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[4], y: rowY(2), width: colW[4], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:return", label: "", systemIcon: returnSymbol, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: colX[4], y: rowY(3), width: colW[4], height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: true, isDisabled: false))
    }

    // 3. Apple-Precision Uniform-Pitch 26-Key QWERTY Layout (All 26 letters share identical width `keyW`, zero Chinese on keys)
    private func buildQwerty26Layout(
        _ specs: inout [KeySpec],
        w: CGFloat,
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        returnSymbol: String
    ) {
        let row1: [(String, String)] = [("q","1"),("w","2"),("e","3"),("r","4"),("t","5"),("y","6"),("u","7"),("i","8"),("o","9"),("p","0")]
        let row2: [(String, String)] = [("a","-"),("s","/"),("d",":"),("f",";"),("g","("),("h",")"),("j","~"),("k","“"),("l","”")]
        let row3: [(String, String)] = [("z","@"),("x","."),("c","#"),("v","、"),("b","?"),("n","!"),("m","…")]

        let isUpper = (shiftState != .off)
        let isKorean = (keyboardMode == .korean && !isEnglish)
        let rCorner: CGFloat = 6.2

        func displayFor(_ key: String, sup: String) -> (main: String, topSup: String) {
            if isKorean, let ch = key.first, let pair = ClickTypeKoreanHangul.keyLabelMap[ch] {
                return (isUpper ? pair.shifted : pair.normal, key.uppercased())
            }
            if isEnglish || keyboardMode == .european || keyboardMode == .japanese {
                return (isUpper ? key.uppercased() : key.lowercased(), sup)
            }
            return (key.uppercased(), sup)
        }

        // Uniform keycap width `w1` across all 26 letter keys (Row 1, Row 2, Row 3)
        let w1 = (usableW - 9 * hGap) / 10.0

        // Row 1 (10 keys)
        for (i, item) in row1.enumerated() {
            let (lbl, sup) = displayFor(item.0, sup: item.1)
            specs.append(KeySpec(
                id: "alpha:\(item.0)", label: lbl, systemIcon: nil, dualLang: nil, superscript: sup, showMicBadge: false,
                frame: CGRect(x: sidePad + CGFloat(i) * (w1 + hGap), y: rowY(0), width: w1, height: keyH), cornerRadius: rCorner,
                isFunctional: false, isPrimaryReturn: false, isDisabled: false
            ))
        }

        // Row 2 (9 keys, identical width `w1`, centered horizontally)
        let row2TotalW = 9 * w1 + 8 * hGap
        let x2Start = (w - row2TotalW) / 2.0
        for (i, item) in row2.enumerated() {
            let (lbl, sup) = displayFor(item.0, sup: item.1)
            specs.append(KeySpec(
                id: "alpha:\(item.0)", label: lbl, systemIcon: nil, dualLang: nil, superscript: sup, showMicBadge: false,
                frame: CGRect(x: x2Start + CGFloat(i) * (w1 + hGap), y: rowY(1), width: w1, height: keyH), cornerRadius: rCorner,
                isFunctional: false, isPrimaryReturn: false, isDisabled: false
            ))
        }

        // Row 3 (Shift + 7 centered keys of identical width `w1` + Backspace with protective outer thumb gap)
        let row3MidW = 7 * w1 + 6 * hGap
        let x3Start = (w - row3MidW) / 2.0
        let maxFnW = max(36, x3Start - sidePad - hGap)
        let fnW = min(maxFnW, max(42, w1 * 1.30))

        let shiftIcon: String = {
            switch shiftState {
            case .off: return "shift"
            case .oneShot: return "shift.fill"
            case .capsLock: return "capslock.fill"
            }
        }()
        specs.append(KeySpec(
            id: "fn:shift", label: "", systemIcon: shiftIcon, dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: sidePad, y: rowY(2), width: fnW, height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: shiftState != .off, isDisabled: false
        ))

        for (i, item) in row3.enumerated() {
            let (lbl, sup) = displayFor(item.0, sup: item.1)
            specs.append(KeySpec(
                id: "alpha:\(item.0)", label: lbl, systemIcon: nil, dualLang: nil, superscript: sup, showMicBadge: false,
                frame: CGRect(x: x3Start + CGFloat(i) * (w1 + hGap), y: rowY(2), width: w1, height: keyH), cornerRadius: rCorner,
                isFunctional: false, isPrimaryReturn: false, isDisabled: false
            ))
        }

        specs.append(KeySpec(
            id: "fn:backspace", label: "", systemIcon: "delete.left", dualLang: nil, superscript: nil, showMicBadge: false,
            frame: CGRect(x: w - sidePad - fnW, y: rowY(2), width: fnW, height: keyH), cornerRadius: rCorner,
            isFunctional: true, isPrimaryReturn: false, isDisabled: false
        ))

        // Row 4: Spacious Spacebar + Monochrome SF Symbols + Dual-Weight CN/EN (Zero Chinese on keys)
        let weights: [CGFloat] = needsGlobeKey
            ? [0.115, 0.095, 0.095, 0.088, 0.312, 0.115, 0.180]
            : [0.125, 0.105, 0.095, 0.365, 0.125, 0.185]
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
        specs.append(KeySpec(id: "fn:123", label: "123", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        if needsGlobeKey {
            specs.append(KeySpec(id: "fn:globe", label: "", systemIcon: "globe", dualLang: nil, superscript: nil, showMicBadge: false,
                                 frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: false, isDisabled: false))
            wi += 1
        }

        specs.append(KeySpec(id: "fn:emoji", label: "", systemIcon: "face.smiling", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        let commaMain = (isEnglish || keyboardMode == .european) ? "," : "，"
        let commaSup = (isEnglish || keyboardMode == .european) ? "." : "。"
        specs.append(KeySpec(id: "sym:\(commaMain)", label: commaMain, systemIcon: nil, dualLang: nil, superscript: commaSup, showMicBadge: false,
                             frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        let spaceText: String = {
            if isTrackingSpace && spaceDragged { return "‹     ›" }
            return isEnglish ? "EN" : ""
        }()
        specs.append(KeySpec(id: "fn:space", label: spaceText, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: !(isTrackingSpace && spaceDragged),
                             frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        specs.append(KeySpec(id: "fn:lang", label: "", systemIcon: nil, dualLang: currentLanguagePairLabel(), superscript: nil, showMicBadge: false,
                             frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        wi += 1

        specs.append(KeySpec(id: "fn:return", label: "", systemIcon: returnSymbol, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextFrame(wi), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: true, isDisabled: false))
    }

    // 4. Numbers & Punctuation Layer (`123` / `#+=`, uniform pitch + proportional Row 4, zero Chinese on keys)
    private func buildNumbersLayer(
        _ specs: inout [KeySpec],
        w: CGFloat,
        sidePad: CGFloat,
        usableW: CGFloat,
        hGap: CGFloat,
        keyH: CGFloat,
        rowY: (Int) -> CGFloat,
        more: Bool,
        returnSymbol: String
    ) {
        let r1 = more ? ["【","】","｛","｝","#","%","^","*","+","="] : ["1","2","3","4","5","6","7","8","9","0"]
        let r2 = more ? ["_","\\","|","～","<",">","€","£","¥","•"]
                      : (isEnglish ? ["-","/",":",";","(",")","$","&","@","\""]
                                   : ["—","/","：","；","（","）","¥","@","“","”"])
        let r3 = more ? ["《","》","「","」","±","×","÷"]
                      : (isEnglish ? [".",",","?","!","'","#","*"]
                                   : ["。","，","、","？","！","…","·"])

        let rCorner: CGFloat = 6.2
        let w10 = (usableW - 9 * hGap) / 10.0

        for (i, s) in r1.enumerated() {
            specs.append(KeySpec(id: "sym:\(s)", label: s, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                                 frame: CGRect(x: sidePad + CGFloat(i) * (w10 + hGap), y: rowY(0), width: w10, height: keyH), cornerRadius: rCorner,
                                 isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        }
        for (i, s) in r2.enumerated() {
            specs.append(KeySpec(id: "sym:\(s)", label: s, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                                 frame: CGRect(x: sidePad + CGFloat(i) * (w10 + hGap), y: rowY(1), width: w10, height: keyH), cornerRadius: rCorner,
                                 isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        }

        let row3MidW = 7 * w10 + 6 * hGap
        let x3Start = (w - row3MidW) / 2.0
        let maxFnW = max(38, x3Start - sidePad - hGap)
        let fnW = min(maxFnW, max(42, w10 * 1.30))

        specs.append(KeySpec(id: "fn:moreSym", label: more ? "123" : "#+=", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: sidePad, y: rowY(2), width: fnW, height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))

        for (i, s) in r3.enumerated() {
            specs.append(KeySpec(id: "sym:\(s)", label: s, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                                 frame: CGRect(x: x3Start + CGFloat(i) * (w10 + hGap), y: rowY(2), width: w10, height: keyH), cornerRadius: rCorner,
                                 isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        }

        specs.append(KeySpec(id: "fn:backspace", label: "", systemIcon: "delete.left", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: CGRect(x: w - sidePad - fnW, y: rowY(2), width: fnW, height: keyH), cornerRadius: rCorner,
                             isFunctional: true, isPrimaryReturn: false, isDisabled: false))

        // Row 4 Proportional: [ABC] [Grid Symbols] [Space] [Return]
        let weights: [CGFloat] = [0.145, 0.115, 0.555, 0.185]
        let netW = usableW - 3 * hGap
        var cx = sidePad
        func nextNumFrame(_ idx: Int) -> CGRect {
            let kw = netW * weights[idx]
            let f = CGRect(x: cx, y: rowY(3), width: kw, height: keyH)
            cx += kw + hGap
            return f
        }

        specs.append(KeySpec(id: "fn:123", label: "ABC", systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextNumFrame(0), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:symbols", label: "", systemIcon: "square.grid.2x2", dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextNumFrame(1), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: false, isDisabled: false))
        let spaceText = (isTrackingSpace && spaceDragged) ? "‹     ›" : ""
        specs.append(KeySpec(id: "fn:space", label: spaceText, systemIcon: nil, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextNumFrame(2), cornerRadius: rCorner, isFunctional: false, isPrimaryReturn: false, isDisabled: false))
        specs.append(KeySpec(id: "fn:return", label: "", systemIcon: returnSymbol, dualLang: nil, superscript: nil, showMicBadge: false,
                             frame: nextNumFrame(3), cornerRadius: rCorner, isFunctional: true, isPrimaryReturn: true, isDisabled: false))
    }

    // MARK: - CoreGraphics + SF Symbols Crisp 60fps Keycap Rendering
    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(ClickTypePalette.keyboardBackground(dark: isDark).cgColor)
        ctx.fill(bounds)

        let mutedColor = ClickTypePalette.mutedForeground(dark: isDark)
        let borderColor = ClickTypePalette.keyBorder(dark: isDark)

        for spec in keySpecs {
            let isPressed = (spec.id == activeKeyID && !spec.isDisabled)
            let drawFrame = isPressed ? spec.frame.insetBy(dx: 0.7, dy: 0.7) : spec.frame
            let path = UIBezierPath(roundedRect: drawFrame, cornerRadius: spec.cornerRadius)

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: 1.0),
                blur: 0,
                color: UIColor(white: 0, alpha: isDark ? 0.48 : 0.17).cgColor
            )
            let fill: UIColor = {
                if spec.isPrimaryReturn {
                    return ClickTypePalette.returnKeyBackground(dark: isDark)
                } else if spec.isFunctional {
                    return isPressed ? ClickTypePalette.letterKeyBackground(dark: isDark) : ClickTypePalette.funcKeyBackground(dark: isDark)
                } else if isPressed {
                    return ClickTypePalette.funcKeyBackground(dark: isDark)
                } else {
                    return ClickTypePalette.letterKeyBackground(dark: isDark)
                }
            }()
            ctx.setFillColor(fill.cgColor)
            path.fill()
            ctx.restoreGState()

            ctx.setStrokeColor(borderColor.cgColor)
            ctx.setLineWidth(0.5)
            path.stroke()

            let fg: UIColor = {
                if spec.isDisabled {
                    return mutedColor.withAlphaComponent(0.40)
                } else if spec.isPrimaryReturn {
                    return ClickTypePalette.returnKeyForeground(dark: isDark)
                } else if spec.id == "fn:space" {
                    return mutedColor
                } else {
                    return ClickTypePalette.keyForeground(dark: isDark)
                }
            }()

            // 1. Subtle monochrome mic hint on spacebar (zero colorful emoji)
            if spec.showMicBadge {
                let micCfg = UIImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
                if let micImg = UIImage(systemName: "mic", withConfiguration: micCfg)?
                    .withTintColor(mutedColor.withAlphaComponent(0.42), renderingMode: .alwaysOriginal) {
                    let mSz = micImg.size
                    let mPt = CGPoint(x: drawFrame.maxX - mSz.width - 7, y: drawFrame.midY - mSz.height / 2)
                    micImg.draw(at: mPt)
                }
            }

            // 2. Superscript (top-right on 26-key, top-left digit on T9)
            if let sup = spec.superscript, !sup.isEmpty {
                let isT9Cell = spec.id.hasPrefix("t9:")
                let supFont = isT9Cell
                    ? UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
                    : UIFont.systemFont(ofSize: 9.2, weight: .regular)
                let supAttrs: [NSAttributedString.Key: Any] = [
                    .font: supFont,
                    .foregroundColor: mutedColor.withAlphaComponent(isT9Cell ? 0.85 : 0.78)
                ]
                let supSize = (sup as NSString).size(withAttributes: supAttrs)
                let supPt = isT9Cell
                    ? CGPoint(x: drawFrame.minX + 6.0, y: drawFrame.minY + 4.0)
                    : CGPoint(x: drawFrame.maxX - supSize.width - 3.5, y: drawFrame.minY + 2.5)
                (sup as NSString).draw(at: supPt, withAttributes: supAttrs)
            }

            // 3. Vector SF Symbol Icon Key
            if let iconName = spec.systemIcon {
                let actualName = (iconName == "delete.left" && isPressed) ? "delete.left.fill" : iconName
                let ptSize: CGFloat = (spec.id == "fn:backspace" || spec.id == "fn:shift") ? 17.0 : 15.5
                let cfg = UIImage.SymbolConfiguration(pointSize: ptSize, weight: spec.isPrimaryReturn ? .semibold : .medium)
                if let img = UIImage(systemName: actualName, withConfiguration: cfg)?
                    .withTintColor(fg, renderingMode: .alwaysOriginal) {
                    let sz = img.size
                    img.draw(at: CGPoint(x: drawFrame.midX - sz.width / 2, y: drawFrame.midY - sz.height / 2))
                }
                continue
            }

            // 4. Dual-Weight Language Indicator (`CN/EN`, `EN/CN`, `JA/EN`, `KO/EN`, `EU/EN`)
            if let pair = spec.dualLang {
                let attr = NSMutableAttributedString(
                    string: pair.active,
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 13.5, weight: .semibold),
                        .foregroundColor: fg
                    ]
                )
                attr.append(NSAttributedString(
                    string: pair.inactive,
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 11.0, weight: .regular),
                        .foregroundColor: mutedColor
                    ]
                ))
                let sz = attr.size()
                attr.draw(at: CGPoint(x: drawFrame.midX - sz.width / 2, y: drawFrame.midY - sz.height / 2))
                continue
            }

            // 5. Standard Crisp Typographic Key Label
            guard !spec.label.isEmpty else { continue }
            let fontSize: CGFloat = {
                if spec.id.hasPrefix("alpha:") { return (isEnglish || keyboardMode == .european || keyboardMode == .japanese) && shiftState == .off ? 21.5 : 19.5 }
                if spec.id.hasPrefix("t9:") { return 16.5 }
                if spec.id.hasPrefix("stk:") { return 20.0 }
                if spec.isFunctional || spec.id == "fn:space" { return 13.5 }
                return 17.5
            }()
            let weight: UIFont.Weight = {
                if spec.isPrimaryReturn || spec.id.hasPrefix("t9:") { return .medium }
                if spec.isFunctional { return .medium }
                return .regular
            }()
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: weight),
                .foregroundColor: fg
            ]
            let size = (spec.label as NSString).size(withAttributes: attrs)
            let yOffset: CGFloat = (spec.superscript != nil && spec.id.hasPrefix("alpha:")) ? 2.2 : (spec.id.hasPrefix("t9:") ? 1.5 : 0)
            let textPt = CGPoint(
                x: drawFrame.midX - size.width / 2,
                y: drawFrame.midY - size.height / 2 + yOffset
            )
            (spec.label as NSString).draw(at: textPt, withAttributes: attrs)
        }
    }

    // MARK: - Touch Handling (Unclipped Bubble + Voronoi Hit-Testing + 2-Thumb Rollover + Rigid Haptics)
    private func showMagnifier(for spec: KeySpec, text: String) {
        bubbleHideWorkItem?.cancel()
        mountBubbleToHost()
        let host = calloutBubble.superview ?? self
        let frameInHost = self.convert(spec.frame, to: host)
        let bw = max(46, frameInHost.width + 14)
        let bh: CGFloat = 48
        let bx = max(4, min(host.bounds.width - bw - 4, frameInHost.midX - bw / 2))
        // Clamp `by >= 2` so Row 0 (`Q..P`) magnifier bubble is never clipped above `UIInputViewController` root bounds
        let by = max(2, frameInHost.minY - bh - 3)
        calloutBubble.text = text
        calloutBubble.frame = CGRect(x: bx, y: by, width: bw, height: bh)
        calloutBubble.isHidden = false
        host.bringSubviewToFront(calloutBubble)
    }

    private func hideMagnifierAfterDelay(_ delay: TimeInterval = 0.07) {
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
        guard drawerContainer.isHidden else { return }
        // Pick the newly arrived touch
        guard let newTouch = touches.first else { return }
        let pt = newTouch.location(in: self)

        if !t9LeftCard.isHidden && t9LeftCard.frame.contains(pt) { return }
        if !handwritingView.isHidden && handwritingView.frame.contains(pt) { return }

        // N-Key Rollover: if previous thumb is still down on a regular character/symbol key, commit it immediately!
        if let existingTouch = activeTouch, existingTouch !== newTouch {
            if isTrackingSpace || touchBeganKeyID == "fn:backspace" {
                return
            }
            let prevPt = existingTouch.location(in: self)
            commitTouchRelease(at: prevPt)
        }

        guard let spec = hitTestKey(at: pt), !spec.isDisabled else { return }

        activeTouch = newTouch
        activeKeyID = spec.id
        touchBeganKeyID = spec.id
        touchStartPt = pt
        isSwipingSuperscript = false
        didTriggerLongPress = false

        // Crisp differentiated rigid haptic pulse
        if spec.isPrimaryReturn {
            ClickTypeHaptics.shared.commitTap()
        } else if spec.isFunctional || spec.id == "fn:lang" {
            ClickTypeHaptics.shared.functionTap()
        } else {
            ClickTypeHaptics.shared.keyTap()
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
                ClickTypeHaptics.shared.commitTap()
                self.resetTouchState()
                self.onKeyAction?(.longPressVoice)
            }
        } else if spec.id.hasPrefix("alpha:") {
            startLongPressTimer { [weak self] in
                guard let self, let curID = self.activeKeyID,
                      let curSpec = self.keySpecs.first(where: { $0.id == curID }) else { return }
                if (self.keyboardMode == .european || self.isEnglish),
                   let ch = curID.dropFirst(6).first,
                   let acc = ClickTypeEuropeanAccents.variants[ch]?.first {
                    let out = (self.shiftState != .off) ? acc.uppercased() : acc
                    self.didTriggerLongPress = true
                    ClickTypeHaptics.shared.commitTap()
                    self.showMagnifier(for: curSpec, text: out)
                    self.onKeyAction?(.symbol(out, autoReturnPrimary: false))
                } else if let sup = curSpec.superscript, !sup.isEmpty {
                    self.didTriggerLongPress = true
                    ClickTypeHaptics.shared.commitTap()
                    self.showMagnifier(for: curSpec, text: sup)
                    self.onKeyAction?(.symbol(sup, autoReturnPrimary: false))
                }
            }
        }
        setNeedsDisplay()
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawerContainer.isHidden,
              let curTouch = activeTouch,
              touches.contains(curTouch),
              touchBeganKeyID != nil else { return }
        let pt = curTouch.location(in: self)

        if touchBeganKeyID == "fn:backspace" {
            return
        }

        if isTrackingSpace {
            if !spaceDragged && abs(pt.x - spaceStartX) >= 7 {
                spaceDragged = true
                stopLongPressTimer()
                ClickTypeHaptics.shared.selectionTick()
                rebuildKeySpec()
                setNeedsDisplay()
            }
            if spaceDragged {
                let stepPx: CGFloat = 9.0
                let steps = Int((pt.x - spaceLastStepX) / stepPx)
                if steps != 0 {
                    ClickTypeHaptics.shared.selectionTick()
                    onKeyAction?(.moveCursor(offset: steps))
                    spaceLastStepX += CGFloat(steps) * stepPx
                }
            }
            return
        }

        if didTriggerLongPress { return }

        // Swipe-down (`dy >= 17pt`) for superscript symbol input on 26-key letters & comma key
        if let curID = activeKeyID,
           let curSpec = keySpecs.first(where: { $0.id == curID }),
           let sup = curSpec.superscript, !sup.isEmpty,
           (curID.hasPrefix("alpha:") || curID.hasPrefix("sym:")) {
            let dy = pt.y - touchStartPt.y
            let dx = abs(pt.x - touchStartPt.x)
            if dy >= 17 && dy > dx {
                if !isSwipingSuperscript {
                    isSwipingSuperscript = true
                    stopLongPressTimer()
                    ClickTypeHaptics.shared.selectionTick()
                    showMagnifier(for: curSpec, text: sup)
                }
                return
            } else if isSwipingSuperscript && dy < 11 {
                isSwipingSuperscript = false
                showMagnifier(for: curSpec, text: curSpec.label)
            }
        }

        // Follow finger smoothly when sliding onto an adjacent key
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
        guard let curTouch = activeTouch, touches.contains(curTouch) else { return }
        let pt = curTouch.location(in: self)
        commitTouchRelease(at: pt)
    }

    private func commitTouchRelease(at pt: CGPoint) {
        stopBackspaceRepeat()
        stopLongPressTimer()
        hideMagnifierAfterDelay(0.065)

        guard drawerContainer.isHidden, let beganID = touchBeganKeyID else {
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
            let sidePad: CGFloat = 3.5
            let alphaPlaneH = max(1, bounds.height * 0.74)
            let normX = Float(max(0, min(1, (pt.x - sidePad) / max(1, bounds.width - sidePad * 2))))
            let normY = Float(max(0, min(1, (pt.y - 6) / alphaPlaneH)))
            let keyW = Float(spec.frame.width / max(1, bounds.width - sidePad * 2))
            onKeyAction?(.letter(ch, normX: normX, normY: normY, keyW: keyW, keyH: 0.333))
        } else if spec.id.hasPrefix("t9:"), let d = spec.id.dropFirst(3).first {
            onKeyAction?(.t9Digit(d))
        } else if spec.id.hasPrefix("stk:"), let s = spec.id.dropFirst(4).first {
            onKeyAction?(.strokeKey(s))
        } else if spec.id.hasPrefix("sym:") {
            let sym = String(spec.id.dropFirst(4))
            let isPrimaryLayer = (layerMode == .primary)
            let shouldAutoReturn = !isPrimaryLayer && Self.sentenceAutoReturnSymbols.contains(sym)
            onKeyAction?(.symbol(sym, autoReturnPrimary: shouldAutoReturn))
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
        if let curTouch = activeTouch, !touches.contains(curTouch) {
            return
        }
        stopBackspaceRepeat()
        stopLongPressTimer()
        hideMagnifierAfterDelay(0)
        resetTouchState()
    }

    private func resetTouchState() {
        activeTouch = nil
        activeKeyID = nil
        touchBeganKeyID = nil
        isSwipingSuperscript = false
        didTriggerLongPress = false
        isTrackingSpace = false
        spaceDragged = false
        rebuildKeySpec()
        setNeedsDisplay()
    }

    /// 无死区按键命中检测：优先精确框体（含 3pt 容差），未命中时通过 Voronoi 最近邻回退（彻底消除 A / L 侧边距与键缝漏触）
    private func hitTestKey(at pt: CGPoint) -> KeySpec? {
        guard bounds.insetBy(dx: -4, dy: -4).contains(pt) else { return nil }
        if let exact = keySpecs.first(where: { $0.frame.insetBy(dx: -3.0, dy: -3.5).contains(pt) }) {
            return exact
        }
        var best: KeySpec?
        var bestDistSq: CGFloat = .greatestFiniteMagnitude
        for spec in keySpecs where !spec.isDisabled {
            let dx = max(0, max(spec.frame.minX - pt.x, pt.x - spec.frame.maxX))
            let dy = max(0, max(spec.frame.minY - pt.y, pt.y - spec.frame.maxY))
            let d2 = dx * dx + dy * dy
            if d2 < bestDistSq && d2 <= 28.0 * 28.0 {
                bestDistSq = d2
                best = spec
            }
        }
        return best
    }

    private func startLongPressTimer(_ block: @escaping () -> Void) {
        stopLongPressTimer()
        longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.40, repeats: false) { _ in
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
        let interval: TimeInterval = backspaceTicks > 10 ? 0.032 : 0.058
        backspaceRepeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.backspaceTicks += 1
                if self.backspaceTicks % 2 == 0 {
                    ClickTypeHaptics.shared.repeatDeleteTick()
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

// MARK: - 60fps Smooth Handwriting Ink Pad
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
            let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .light)
            if let penImg = UIImage(systemName: showLookupHint ? "text.magnifyingglass" : "scribble.variable", withConfiguration: cfg)?
                .withTintColor(ClickTypePalette.mutedForeground(dark: isDark).withAlphaComponent(0.38), renderingMode: .alwaysOriginal) {
                let sz = penImg.size
                penImg.draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2))
            }
        }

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
        ClickTypeHaptics.shared.selectionTick()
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

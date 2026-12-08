import UIKit

/// 极轻量原生绘制 26 键 + 123 符号 + Emoji 面板 + 候选展开网格（零重型 AutoLayout 开销，扩展自身 Dirty RAM < 3 MB）
///
/// 版式遵循 iOS 系统键盘：左右 3pt 边距、6pt 键间距、四行等高，键帽之间的空隙归属最近的键（无触控死区）。
@MainActor
public final class ClickTypeCanvasView: UIView {

    public enum LayerMode: Equatable {
        case alpha
        /// 九键拼音（左侧音节/标点栏 + 3×3 字母键 + 右侧功能列）
        case t9
        /// 九宫格数字键盘
        case numpad
        case numbers(moreSymbols: Bool)
        case emoji
    }

    public enum ShiftState {
        case off
        case once
        case locked
    }

    public enum KeyAction {
        case letter(Character, normX: Float, normY: Float, keyW: Float, keyH: Float)
        case symbol(String)
        case shift
        case backspace
        case toggle123
        case secondaryMode
        case toggleMoreSymbols
        case space
        case moveCursor(offset: Int)
        case returnKey
        /// 九键数字键 '2'...'9'
        case t9Key(Character)
        /// 九键 1 键：输入中为分词，空闲时打开符号面板
        case t9One
        /// 清空当前拼音串（重输）
        case clearComposition
        case openEmoji
        case openSymbols
        case backToLetters
        /// 左侧栏音节选项（索引对应 `t9Options`）
        case selectT9Option(Int)
        /// 长按「中/英」：在全键盘与九键之间切换
        case toggleLayout
    }

    public var onKeyAction: ((KeyAction) -> Void)?
    public var onSelectGridCandidate: ((Int) -> Void)?

    public private(set) var layerMode: LayerMode = .alpha
    public var isEnglish: Bool = false { didSet { if oldValue != isEnglish { reloadKeys() } } }
    public var shiftState: ShiftState = .off { didSet { if oldValue != shiftState { reloadKeys() } } }
    public var isShuangpin: Bool = false { didSet { if oldValue != isShuangpin { reloadKeys() } } }
    public var returnKeyTitle: String = "换行" { didSet { if oldValue != returnKeyTitle { reloadKeys() } } }
    /// 普通换行用回车箭头图标；发送、搜索、确定等动作仍显示文字
    private var returnKeySymbol: String? { returnKeyTitle == "换行" ? "return" : nil }
    /// 发送 / 搜索 / 前往等动作型回车使用强调色；普通换行保持功能键灰阶（与系统键盘一致）
    public var returnKeyIsAction: Bool = false { didSet { if oldValue != returnKeyIsAction { reloadKeys() } } }
    public var returnKeyEnabled: Bool = true { didSet { if oldValue != returnKeyEnabled { reloadKeys() } } }
    /// 宿主设备需要键盘自带「切换输入法」地球键时置为 true
    public var showsGlobeKey: Bool = false { didSet { if oldValue != showsGlobeKey { reloadKeys() } } }
    /// 画布上方可供按键气泡伸出的高度（即候选栏高度）
    public var calloutHeadroom: CGFloat = 44
    /// 是否有未上屏的拼音串（决定九键 1 键文案）
    public var isComposing: Bool = false { didSet { if oldValue != isComposing { reloadKeys() } } }
    /// 九键左侧栏的音节选项；为空时显示常用标点
    public var t9Options: [String] = [] { didSet { if oldValue != t9Options { reloadSideColumn() } } }

    /// 覆盖在地球键上的透明按钮：系统要求由真实控件事件驱动 `handleInputModeList(from:with:)`
    public let globeButton = UIButton(type: .custom)

    // MARK: - Key Model
    private enum KeyKind: Equatable {
        case letter(Character)
        case symbol(String)
        case shift
        case backspace
        case layerToggle
        case secondary
        case moreSymbols
        case globe
        case space
        case returnKey
        case t9Digit(Character)
        case t9One
        case clear
        case emoji
        case symbols
        case back
        /// 数字键盘上的数字 / 符号键：直接输入，无放大气泡
        case padSymbol(String)
    }

    private enum KeyStyle {
        case character
        case function
        case accent
        case plain
    }

    private struct Key {
        let id: String
        let kind: KeyKind
        let label: String
        let symbolName: String?
        let frame: CGRect
        let style: KeyStyle

        /// 字符键：按下显示气泡、手指滑动时可在相邻字符键之间切换
        var isCharacterKey: Bool {
            switch kind {
            case .letter, .symbol: return true
            default: return false
            }
        }
    }

    private struct Metrics {
        let sidePad: CGFloat
        let hGap: CGFloat
        let vGap: CGFloat
        let topPad: CGFloat
        let keyH: CGFloat
        let compact: Bool

        func rowY(_ row: Int) -> CGFloat {
            topPad + CGFloat(row) * (keyH + vGap)
        }
    }

    private var keys: [Key] = []
    private var theme = ClickTypeTheme.resolve(id: .carbon, dark: true)
    private var themeApplied = false

    // MARK: - Touch State
    private var activeTouch: UITouch?
    private var activeKeyID: String?
    private var lastTouchPoint: CGPoint = .zero

    private let callout = KeyCalloutView()
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    // 长按退格 350ms -> 60ms -> 32ms 连续加速定时器
    private var backspaceDelayTimer: Timer?
    private var backspaceRepeatTimer: Timer?
    private var backspaceTicks: Int = 0

    // 长按：九键数字键输入数字，「中/英」切换键盘布局
    private var longPressTimer: Timer?
    private var longPressFired: Bool = false

    // 九键 / 数字键盘左侧可滚动栏
    private let sideColumn = T9SideColumnView()

    // 空格键左右拖动实时移动光标状态
    private var spaceDragged: Bool = false
    private var spaceStartX: CGFloat = 0
    private var spaceLastStepX: CGFloat = 0

    // 覆盖式候选展开网格抽屉（不改变 4 行键位高度）
    private let drawerContainer = UIView()
    private let filterSeg = UISegmentedControl(items: ["全部", "单字", "词组"])
    private let drawerScroll = UIScrollView()
    private var drawerCandidates: [ClickTypeCandidate] = []
    private var drawerLaidOutWidth: CGFloat = -1
    private var isDrawerVisible: Bool { !drawerContainer.isHidden }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        // 允许多指：快速双拇指输入时，第二指落下即提交第一指，避免丢键
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw

        globeButton.isHidden = true
        globeButton.accessibilityLabel = "切换输入法"
        addSubview(globeButton)

        sideColumn.isHidden = true
        sideColumn.onSelect = { [weak self] index, text in
            guard let self else { return }
            // 另一指仍按着主键区时，先提交那一键，保证输入顺序与按下顺序一致
            if self.activeTouch != nil {
                self.finishActiveTouch(commit: true)
            }
            UIDevice.current.playInputClick()
            if ClickTypePreferences.shared.hapticEnabled {
                self.haptic.impactOccurred()
            }
            if self.layerMode == .t9 && !self.t9Options.isEmpty {
                self.onKeyAction?(.selectT9Option(index))
            } else {
                self.onKeyAction?(.symbol(text))
            }
        }
        addSubview(sideColumn)

        setupDrawerOverlay()

        callout.isHidden = true
        addSubview(callout)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupDrawerOverlay() {
        drawerContainer.isHidden = true
        drawerContainer.backgroundColor = .clear
        addSubview(drawerContainer)

        filterSeg.selectedSegmentIndex = 0
        filterSeg.addTarget(self, action: #selector(handleFilterChanged), for: .valueChanged)
        drawerContainer.addSubview(filterSeg)

        drawerScroll.alwaysBounceVertical = true
        drawerScroll.showsVerticalScrollIndicator = false
        drawerContainer.addSubview(drawerScroll)
    }

    // MARK: - Public API
    public func setLayerMode(_ mode: LayerMode) {
        guard mode != layerMode else { return }
        cancelActiveTouch()
        layerMode = mode
        reloadKeys()
    }

    public func applyTheme(_ theme: ClickTypeTheme) {
        // 主题未变时不重建抽屉按钮，避免打断正在进行的点按
        if themeApplied && theme.id == self.theme.id && theme.isDark == self.theme.isDark { return }
        themeApplied = true
        self.theme = theme
        callout.apply(theme: theme)
        sideColumn.apply(theme: theme)
        filterSeg.overrideUserInterfaceStyle = theme.isDark ? .dark : .light
        drawerLaidOutWidth = -1
        if isDrawerVisible {
            reloadDrawerGrid()
        }
        setNeedsDisplay()
    }

    public func showCandidateDrawer(_ show: Bool, candidates: [ClickTypeCandidate]) {
        drawerCandidates = show ? candidates : []
        let wasVisible = isDrawerVisible
        drawerContainer.isHidden = !show
        // 侧栏是真实子视图，抽屉展开时需一并隐藏，否则会透出在网格下方
        sideColumn.isHidden = show || !(layerMode == .t9 || layerMode == .numpad)
        if show {
            cancelActiveTouch()
            if !wasVisible {
                filterSeg.selectedSegmentIndex = 0
            }
            reloadDrawerGrid()
            drawerScroll.setContentOffset(.zero, animated: false)
        }
        if wasVisible != show {
            setNeedsDisplay()
        }
    }

    /// 键盘收起 / 面板切换时终止当前按压，确保退格连发定时器不会残留
    public func cancelActiveTouch() {
        finishActiveTouch(commit: false)
    }

    // MARK: - Layout
    public override func layoutSubviews() {
        super.layoutSubviews()
        rebuildKeys()
        drawerContainer.frame = bounds
        let segH: CGFloat = 32 // 系统分段控件的标准高度
        filterSeg.frame = CGRect(x: 8, y: 6, width: min(200, max(0, bounds.width - 16)), height: segH)
        let gridY = filterSeg.frame.maxY + 8
        drawerScroll.frame = CGRect(x: 8, y: gridY, width: max(0, bounds.width - 16), height: max(0, bounds.height - gridY))
        if isDrawerVisible && drawerLaidOutWidth != drawerScroll.bounds.width {
            reloadDrawerGrid()
        }
    }

    private func currentMetrics() -> Metrics {
        let compact = bounds.height < 190
        let vGap: CGFloat = compact ? 6 : 10
        let topPad: CGFloat = compact ? 4 : 6
        let bottomPad: CGFloat = 4
        let keyH = max(24, (bounds.height - topPad - bottomPad - vGap * 3) / 4)
        return Metrics(sidePad: 3, hGap: 6, vGap: vGap, topPad: topPad, keyH: keyH, compact: compact)
    }

    private func reloadKeys() {
        rebuildKeys()
        setNeedsDisplay()
    }

    private func rebuildKeys() {
        let w = bounds.width
        guard w > 40, bounds.height > 40 else {
            keys = []
            return
        }
        let m = currentMetrics()
        if layerMode == .t9 || layerMode == .numpad {
            keys = buildKeypadLayout(metrics: m, width: w)
            return
        }
        sideColumn.isHidden = true
        var out: [Key] = []

        let usableW = w - m.sidePad * 2
        // 标准字符键宽：一行 10 键
        let kw = (usableW - 9 * m.hGap) / 10
        let fnW = floor(kw * 1.3)

        func centeredRowStart(count: Int, keyW: CGFloat) -> CGFloat {
            (w - (CGFloat(count) * keyW + CGFloat(count - 1) * m.hGap)) / 2
        }

        func appendRow(_ labels: [String], row: Int, startX: CGFloat, keyW: CGFloat, make: (String) -> (id: String, kind: KeyKind, label: String)) {
            for (i, raw) in labels.enumerated() {
                let spec = make(raw)
                out.append(Key(
                    id: spec.id, kind: spec.kind, label: spec.label, symbolName: nil,
                    frame: CGRect(x: startX + CGFloat(i) * (keyW + m.hGap), y: m.rowY(row), width: keyW, height: m.keyH),
                    style: .character
                ))
            }
        }

        let uppercase = shiftState != .off
        let letterSpec: (String) -> (id: String, kind: KeyKind, label: String) = { raw in
            (id: "alpha:\(raw)", kind: .letter(Character(raw)), label: uppercase ? raw.uppercased() : raw)
        }
        let symbolSpec: (String) -> (id: String, kind: KeyKind, label: String) = { raw in
            (id: "sym:\(raw)", kind: .symbol(raw), label: raw)
        }
        let backspaceFrame = CGRect(x: w - m.sidePad - fnW, y: m.rowY(2), width: fnW, height: m.keyH)
        let leftFnFrame = CGRect(x: m.sidePad, y: m.rowY(2), width: fnW, height: m.keyH)

        switch layerMode {
        case .alpha:
            appendRow(["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"], row: 0, startX: m.sidePad, keyW: kw, make: letterSpec)
            appendRow(["a", "s", "d", "f", "g", "h", "j", "k", "l"], row: 1,
                      startX: centeredRowStart(count: 9, keyW: kw), keyW: kw, make: letterSpec)
            let shiftIcon: String = {
                switch shiftState {
                case .off: return "shift"
                case .once: return "shift.fill"
                case .locked: return "capslock.fill"
                }
            }()
            out.append(Key(id: "fn:shift", kind: .shift, label: "", symbolName: shiftIcon, frame: leftFnFrame, style: .function))
            appendRow(["z", "x", "c", "v", "b", "n", "m"], row: 2,
                      startX: centeredRowStart(count: 7, keyW: kw), keyW: kw, make: letterSpec)
            out.append(Key(id: "fn:backspace", kind: .backspace, label: "", symbolName: "delete.left", frame: backspaceFrame, style: .function))

        case .t9, .numpad:
            break

        case .numbers(let more):
            let r1 = more ? ["【", "】", "《", "》", "#", "%", "^", "*", "+", "="]
                          : ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
            let r2 = more ? ["_", "\\", "|", "～", "<", ">", "€", "£", "°", "•"]
                          : (isEnglish ? ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
                                       : ["—", "/", "：", "；", "（", "）", "¥", "@", "“", "”"])
            let r3 = more ? ["「", "」", "『", "』", "±", "×", "÷"]
                          : (isEnglish ? [".", ",", "?", "!", "'", "#", "*"]
                                       : ["、", "？", "！", "·", "…", "‘", "’"])
            appendRow(r1, row: 0, startX: m.sidePad, keyW: kw, make: symbolSpec)
            appendRow(r2, row: 1, startX: m.sidePad, keyW: kw, make: symbolSpec)
            out.append(Key(id: "fn:moreSym", kind: .moreSymbols, label: more ? "123" : "#+=", symbolName: nil, frame: leftFnFrame, style: .function))
            appendRow(r3, row: 2, startX: centeredRowStart(count: 7, keyW: kw), keyW: kw, make: symbolSpec)
            out.append(Key(id: "fn:backspace", kind: .backspace, label: "", symbolName: "delete.left", frame: backspaceFrame, style: .function))

        case .emoji:
            let emojis: [[String]] = [
                ["😀", "😂", "🥹", "😊", "😍", "🤔", "😎", "😭"],
                ["👍", "👏", "🙏", "💪", "🎉", "🔥", "✨", "❤️"],
                ["✅", "👀", "💡", "🚀", "☕", "🌙", "🍀"]
            ]
            let cols = 8
            let ew = (usableW - CGFloat(cols - 1) * m.hGap) / CGFloat(cols)
            for (rowIdx, rowArr) in emojis.enumerated() {
                for (colIdx, em) in rowArr.enumerated() {
                    out.append(Key(
                        id: "sym:\(em)", kind: .symbol(em), label: em, symbolName: nil,
                        frame: CGRect(x: m.sidePad + CGFloat(colIdx) * (ew + m.hGap), y: m.rowY(rowIdx), width: ew, height: m.keyH),
                        style: .plain
                    ))
                }
            }
            // 表情面板同样保留退格键
            out.append(Key(
                id: "fn:backspace", kind: .backspace, label: "", symbolName: "delete.left",
                frame: CGRect(x: w - m.sidePad - ew, y: m.rowY(2), width: ew, height: m.keyH),
                style: .function
            ))
        }

        // 底行：[123/拼音] [地球] [中/英 或 表情] [，] [空格] [。] [回车]
        let y4 = m.rowY(3)
        let wLayer = floor(kw * 1.25)
        let wSecondary = floor(kw * 1.25)
        let wGlobe = showsGlobeKey ? floor(kw * 1.25) : 0
        let wPunct = floor(kw)
        let wReturn = floor(kw * 2.2)
        // 窄屏且需要地球键时让出逗号键，保证空格键足够宽
        let showsComma = !(showsGlobeKey && w < 380)

        var fixed = wLayer + wSecondary + wPunct + wReturn
        var gapCount: CGFloat = 4
        if showsGlobeKey { fixed += wGlobe; gapCount += 1 }
        if showsComma { fixed += wPunct; gapCount += 1 }
        let wSpace = max(40, usableW - fixed - gapCount * m.hGap)

        let layerLabel: String = {
            if case .alpha = layerMode { return "123" }
            return isEnglish ? "ABC" : "拼音"
        }()

        var curX = m.sidePad
        func appendBottom(_ id: String, _ kind: KeyKind, label: String, symbol: String?, width: CGFloat, style: KeyStyle) {
            out.append(Key(id: id, kind: kind, label: label, symbolName: symbol,
                           frame: CGRect(x: curX, y: y4, width: width, height: m.keyH), style: style))
            curX += width + m.hGap
        }

        appendBottom("fn:123", .layerToggle, label: layerLabel, symbol: nil, width: wLayer, style: .function)
        var globeFrame: CGRect?
        if showsGlobeKey {
            globeFrame = CGRect(x: curX, y: y4, width: wGlobe, height: m.keyH)
            appendBottom("fn:globe", .globe, label: "", symbol: "globe", width: wGlobe, style: .function)
        }
        switch layerMode {
        case .alpha:
            appendBottom("fn:sec", .secondary, label: "中/英", symbol: nil, width: wSecondary, style: .function)
        case .numbers:
            appendBottom("fn:sec", .secondary, label: "", symbol: "face.smiling", width: wSecondary, style: .function)
        case .emoji:
            appendBottom("fn:sec", .secondary, label: "123", symbol: nil, width: wSecondary, style: .function)
        case .t9, .numpad:
            break
        }
        if showsComma {
            let comma = isEnglish ? "," : "，"
            appendBottom("punct:\(comma)", .symbol(comma), label: comma, symbol: nil, width: wPunct, style: .character)
        }
        let spaceLabel: String = {
            if spaceDragged { return "‹  移动光标  ›" }
            if isEnglish { return "space" }
            return isShuangpin ? "小鹤双拼" : "空格"
        }()
        appendBottom("fn:space", .space, label: spaceLabel, symbol: nil, width: wSpace, style: .character)
        let period = isEnglish ? "." : "。"
        appendBottom("punct:\(period)", .symbol(period), label: period, symbol: nil, width: wPunct, style: .character)
        let returnStyle: KeyStyle = (returnKeyIsAction && returnKeyEnabled) ? .accent : .function
        appendBottom("fn:return", .returnKey, label: returnKeyTitle, symbol: returnKeySymbol, width: wReturn, style: returnStyle)

        keys = out

        if let gf = globeFrame {
            globeButton.frame = gf
            globeButton.isHidden = false
        } else {
            globeButton.isHidden = true
        }
    }

    // MARK: - Nine-Key & Number Pad Layout
    /// 版式：左侧栏 | 3 列主键 | 右侧功能列，底行独立。左右两列等宽，主键三列等宽
    private func buildKeypadLayout(metrics m: Metrics, width w: CGFloat) -> [Key] {
        var out: [Key] = []
        let usableW = w - m.sidePad * 2
        let sideW = floor(usableW * 0.165)
        let keyW = (usableW - sideW * 2 - m.hGap * 4) / 3
        let colX: (Int) -> CGFloat = { col in m.sidePad + sideW + m.hGap + CGFloat(col) * (keyW + m.hGap) }
        let rightX = w - m.sidePad - sideW

        func add(_ id: String, _ kind: KeyKind, label: String, symbol: String? = nil, frame: CGRect, style: KeyStyle) {
            out.append(Key(id: id, kind: kind, label: label, symbolName: symbol, frame: frame, style: style))
        }
        func cell(_ col: Int, _ row: Int) -> CGRect {
            CGRect(x: colX(col), y: m.rowY(row), width: keyW, height: m.keyH)
        }
        func right(_ row: Int) -> CGRect {
            CGRect(x: rightX, y: m.rowY(row), width: sideW, height: m.keyH)
        }

        // 左侧栏占据前三行
        sideColumn.frame = CGRect(x: m.sidePad, y: m.rowY(0), width: sideW, height: m.rowY(2) + m.keyH - m.rowY(0))
        sideColumn.isHidden = isDrawerVisible

        let radius = m.compact ? min(theme.keyCornerRadius, 6) : theme.keyCornerRadius
        sideColumn.cornerRadius = radius

        let y4 = m.rowY(3)
        var globeFrame: CGRect?

        if layerMode == .t9 {
            let groups: [[(Character, String)]] = [
                [("1", isComposing ? "分词" : "@#"), ("2", "ABC"), ("3", "DEF")],
                [("4", "GHI"), ("5", "JKL"), ("6", "MNO")],
                [("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ")]
            ]
            for (row, items) in groups.enumerated() {
                for (col, item) in items.enumerated() {
                    let kind: KeyKind = item.0 == "1" ? .t9One : .t9Digit(item.0)
                    add("t9:\(item.0)", kind, label: item.1, frame: cell(col, row), style: .character)
                }
            }
            add("fn:backspace", .backspace, label: "", symbol: "delete.left", frame: right(0), style: .function)
            add("fn:clear", .clear, label: "重输", frame: right(1), style: .function)
            add("fn:emoji", .emoji, label: "", symbol: "face.smiling", frame: right(2), style: .function)

            // 底行：[符号] [123] [地球] [空格] [中/英] [回车]
            let middleW = keyW * 3 + m.hGap * 2
            let smallW = floor(middleW * 0.24)
            var x = m.sidePad
            add("fn:symbols", .symbols, label: "符号", frame: CGRect(x: x, y: y4, width: sideW, height: m.keyH), style: .function)
            x += sideW + m.hGap
            add("fn:123", .layerToggle, label: "123", frame: CGRect(x: x, y: y4, width: smallW, height: m.keyH), style: .function)
            x += smallW + m.hGap
            var spaceW = middleW - smallW * 2 - m.hGap * 2
            if showsGlobeKey {
                let gw = smallW
                globeFrame = CGRect(x: x, y: y4, width: gw, height: m.keyH)
                add("fn:globe", .globe, label: "", symbol: "globe", frame: globeFrame!, style: .function)
                x += gw + m.hGap
                spaceW -= gw + m.hGap
            }
            let spaceLabel = spaceDragged ? "‹  移动光标  ›" : "空格"
            add("fn:space", .space, label: spaceLabel, frame: CGRect(x: x, y: y4, width: spaceW, height: m.keyH), style: .character)
            x += spaceW + m.hGap
            add("fn:sec", .secondary, label: "中/英", frame: CGRect(x: x, y: y4, width: smallW, height: m.keyH), style: .function)
        } else {
            for row in 0..<3 {
                for col in 0..<3 {
                    let digit = String(row * 3 + col + 1)
                    add("pad:\(digit)", .padSymbol(digit), label: digit, frame: cell(col, row), style: .character)
                }
            }
            add("fn:backspace", .backspace, label: "", symbol: "delete.left", frame: right(0), style: .function)
            add("pad:.", .padSymbol("."), label: ".", frame: right(1), style: .function)
            add("pad:@", .padSymbol("@"), label: "@", frame: right(2), style: .function)

            // 底行：[返回] [空格] [0（占两列）] [回车]
            var x = m.sidePad
            add("fn:back", .back, label: "返回", frame: CGRect(x: x, y: y4, width: sideW, height: m.keyH), style: .function)
            x += sideW + m.hGap
            var spaceW = keyW
            if showsGlobeKey {
                let gw = floor(keyW * 0.45)
                globeFrame = CGRect(x: x, y: y4, width: gw, height: m.keyH)
                add("fn:globe", .globe, label: "", symbol: "globe", frame: globeFrame!, style: .function)
                x += gw + m.hGap
                spaceW -= gw + m.hGap
            }
            add("fn:space", .space, label: spaceDragged ? "‹ ›" : "空格", frame: CGRect(x: x, y: y4, width: spaceW, height: m.keyH), style: .character)
            x += spaceW + m.hGap
            add("pad:0", .padSymbol("0"), label: "0", frame: CGRect(x: x, y: y4, width: keyW * 2 + m.hGap, height: m.keyH), style: .character)
        }

        let returnStyle: KeyStyle = (returnKeyIsAction && returnKeyEnabled) ? .accent : .function
        add("fn:return", .returnKey, label: returnKeyTitle, symbol: returnKeySymbol, frame: CGRect(x: rightX, y: y4, width: sideW, height: m.keyH), style: returnStyle)

        if let gf = globeFrame {
            globeButton.frame = gf
            globeButton.isHidden = false
        } else {
            globeButton.isHidden = true
        }
        reloadSideColumn()
        return out
    }

    private func reloadSideColumn() {
        guard !sideColumn.isHidden || layerMode == .t9 || layerMode == .numpad else { return }
        switch layerMode {
        case .t9:
            if !t9Options.isEmpty {
                sideColumn.setItems(t9Options, monospaced: true)
            } else {
                sideColumn.setItems(["，", "。", "？", "！", "、", "：", "；", "…", "～", "“", "”"], monospaced: false)
            }
        case .numpad:
            sideColumn.setItems(["+", "-", "*", "/", "=", "%", ",", ":", "#", "(", ")"], monospaced: false)
        default:
            break
        }
    }

    // MARK: - Candidate Drawer
    private func reloadDrawerGrid() {
        drawerScroll.subviews.forEach { $0.removeFromSuperview() }
        let gridW = drawerScroll.bounds.width
        drawerLaidOutWidth = gridW
        guard gridW > 40 else { return }

        let mode = filterSeg.selectedSegmentIndex
        let filtered = drawerCandidates.filter { c in
            if mode == 1 { return c.word.count == 1 }
            if mode == 2 { return c.word.count > 1 }
            return true
        }

        let cols = max(4, Int(gridW / 74))
        let gap: CGFloat = 6
        let unitW = (gridW - CGFloat(cols - 1) * gap) / CGFloat(cols)
        let cellH: CGFloat = 44 // 点按热区不低于 44pt
        let font = theme.serifFont(ofSize: 18)

        var col = 0
        var row = 0
        for cand in filtered {
            // 按文字实际宽度决定占用的列数，长句不被截断
            let textW = (cand.word as NSString).size(withAttributes: [.font: font]).width + 20
            let span = min(cols, max(1, Int(ceil((textW + gap) / (unitW + gap)))))
            if col + span > cols {
                col = 0
                row += 1
            }
            let btn = UIButton(type: .system)
            btn.tag = cand.id
            btn.frame = CGRect(
                x: CGFloat(col) * (unitW + gap),
                y: CGFloat(row) * (cellH + gap),
                width: unitW * CGFloat(span) + CGFloat(span - 1) * gap,
                height: cellH
            )
            btn.backgroundColor = theme.keyFill
            btn.setTitleColor(theme.keyText, for: .normal)
            btn.setTitle(cand.word, for: .normal)
            btn.titleLabel?.font = font
            btn.titleLabel?.lineBreakMode = .byTruncatingTail
            btn.layer.cornerRadius = theme.keyCornerRadius
            btn.layer.cornerCurve = .continuous
            if theme.keyStrokeWidth > 0 {
                btn.layer.borderWidth = theme.keyStrokeWidth
                btn.layer.borderColor = theme.keyStroke.cgColor
            }
            btn.addTarget(self, action: #selector(handleDrawerCandTap(_:)), for: .touchUpInside)
            drawerScroll.addSubview(btn)

            col += span
            if col >= cols {
                col = 0
                row += 1
            }
        }
        let totalRows = col == 0 ? row : (row + 1)
        drawerScroll.contentSize = CGSize(width: gridW, height: CGFloat(totalRows) * (cellH + gap) + 4)
    }

    @objc private func handleFilterChanged() {
        reloadDrawerGrid()
        drawerScroll.setContentOffset(.zero, animated: false)
    }

    @objc private func handleDrawerCandTap(_ sender: UIButton) {
        onSelectGridCandidate?(sender.tag)
    }

    // MARK: - Drawing
    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !isDrawerVisible else { return }
        let m = currentMetrics()
        for key in keys where key.frame.intersects(rect) {
            drawKey(key, metrics: m, in: ctx)
        }
    }

    private func drawKey(_ key: Key, metrics m: Metrics, in ctx: CGContext) {
        let pressed = (key.id == activeKeyID)
        let t = theme

        var fill: UIColor
        var fg: UIColor
        switch key.style {
        case .character:
            // 字符键按下时由气泡承担反馈；空格键没有气泡，直接变色
            let usesCallout = key.isCharacterKey
            fill = (pressed && !usesCallout) ? t.keyPressedFill : t.keyFill
            fg = t.keyText
        case .function:
            fill = pressed ? t.functionKeyPressedFill : t.functionKeyFill
            fg = t.functionKeyText
            if key.kind == .shift && shiftState != .off {
                // Shift 生效：键面提亮一档，图标换成强调色
                fill = t.functionKeyPressedFill
                fg = t.accent
            }
        case .accent:
            // 动作型回车（发送 / 搜索 / 前往）：底色与功能键相同，只有文字用强调色
            fill = pressed ? t.functionKeyPressedFill : t.functionKeyFill
            fg = t.accent
        case .plain:
            fill = pressed ? t.functionKeyFill : .clear
            fg = t.keyText
        }
        if key.kind == .returnKey && !returnKeyEnabled {
            fg = fg.withAlphaComponent(0.35)
        }
        if key.kind == .space {
            fg = t.secondaryText
        }

        let radius = m.compact ? min(t.keyCornerRadius, 6) : t.keyCornerRadius
        let path = UIBezierPath(roundedRect: key.frame, cornerRadius: radius)

        if key.style != .plain || pressed {
            // 纯平：只填色，不画投影
            ctx.setFillColor(fill.cgColor)
            ctx.addPath(path.cgPath)
            ctx.fillPath()

            if t.keyStrokeWidth > 0 && key.style != .plain {
                let inset = t.keyStrokeWidth / 2
                let strokePath = UIBezierPath(roundedRect: key.frame.insetBy(dx: inset, dy: inset), cornerRadius: max(0, radius - inset))
                ctx.setStrokeColor(t.keyStroke.cgColor)
                ctx.setLineWidth(t.keyStrokeWidth)
                ctx.addPath(strokePath.cgPath)
                ctx.strokePath()
            }
        }

        if let symbolName = key.symbolName {
            var name = symbolName
            if key.kind == .backspace && pressed { name = "delete.left.fill" }
            // 回车图标笔画少，略放大才与旁边的文字键等重
            let symbolSize: CGFloat = (m.compact ? 16 : 19) + (key.kind == .returnKey ? 1 : 0)
            let config = t.symbolConfiguration(pointSize: symbolSize)
            if let img = UIImage(systemName: name, withConfiguration: config)?
                .withTintColor(fg, renderingMode: .alwaysOriginal) {
                img.draw(at: CGPoint(x: key.frame.midX - img.size.width / 2, y: key.frame.midY - img.size.height / 2))
            }
            return
        }

        if key.kind == .secondary && (layerMode == .alpha || layerMode == .t9) {
            drawLanguageLabel(in: key.frame, primary: fg, metrics: m)
            return
        }

        if case .t9Digit(let digit) = key.kind {
            drawT9Key(key, digit: String(digit), color: fg, metrics: m)
            return
        }
        if key.kind == .t9One {
            drawT9Key(key, digit: "1", color: fg, metrics: m)
            return
        }

        let font = labelFont(for: key, metrics: m)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
        let text = key.label as NSString
        let size = text.size(withAttributes: attrs)
        // 小写字母视觉重心偏低，略微上提 1pt 以实现光学居中
        let lift: CGFloat = {
            if case .letter = key.kind, shiftState == .off { return 1 }
            return 0
        }()
        text.draw(at: CGPoint(x: key.frame.midX - size.width / 2, y: key.frame.midY - size.height / 2 - lift), withAttributes: attrs)
    }

    /// 九键字母键：居中大写字母组，右上角角标数字
    private func drawT9Key(_ key: Key, digit: String, color: UIColor, metrics m: Metrics) {
        let isWord = key.label.unicodeScalars.contains { $0.value > 0x7F }
        // 四字母键（PQRS / WXYZ）略收字号，给右上角角标留出空间
        let size: CGFloat = isWord ? 17 : (key.label.count >= 4 ? 18 : 20)
        let font = theme.font(ofSize: m.compact ? min(size, 17) : size, weight: isWord ? nil : .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: isWord ? 0 : 1.2]
        let text = key.label as NSString
        let textSize = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: key.frame.midX - textSize.width / 2, y: key.frame.midY - textSize.height / 2), withAttributes: attrs)

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: theme.font(ofSize: m.compact ? 9.5 : 10.5, weight: .medium),
            .foregroundColor: theme.secondaryText
        ]
        let badge = digit as NSString
        let bs = badge.size(withAttributes: badgeAttrs)
        badge.draw(at: CGPoint(x: key.frame.maxX - bs.width - 6, y: key.frame.minY + 4), withAttributes: badgeAttrs)
    }

    /// 「中/英」键：当前语言用主色，另一种用次级色，一眼可辨当前状态
    private func drawLanguageLabel(in frame: CGRect, primary: UIColor, metrics m: Metrics) {
        let font = theme.font(ofSize: m.compact ? 14 : 15.5, weight: .medium)
        let dim = theme.secondaryText
        let zh = (isShuangpin && layerMode == .alpha) ? "双" : "中"
        let str = NSMutableAttributedString()
        str.append(NSAttributedString(string: zh, attributes: [.font: font, .foregroundColor: isEnglish ? dim : primary]))
        str.append(NSAttributedString(string: "/", attributes: [.font: font, .foregroundColor: dim]))
        str.append(NSAttributedString(string: "英", attributes: [.font: font, .foregroundColor: isEnglish ? primary : dim]))
        let size = str.size()
        str.draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
    }

    private func labelFont(for key: Key, metrics m: Metrics) -> UIFont {
        switch key.kind {
        case .letter:
            let lower = shiftState == .off
            return theme.font(ofSize: m.compact ? (lower ? 21 : 19) : (lower ? 25 : 22))
        case .symbol:
            if key.style == .plain {
                return .systemFont(ofSize: m.compact ? 22 : 27) // 表情面板：emoji 不随主题换字体
            }
            return theme.font(ofSize: m.compact ? 18 : 21)
        case .space:
            return theme.font(ofSize: m.compact ? 13.5 : 14.5)
        case .padSymbol(let sym):
            let isDigit = sym.count == 1 && sym.first?.isNumber == true
            return theme.font(ofSize: m.compact ? 20 : (isDigit ? 25 : 20))
        default:
            // 文字功能键（123、重输、发送…）
            return theme.font(ofSize: m.compact ? 14 : 16)
        }
    }

    // MARK: - Touch Handling (Normalized 2D Gaussian Coordinates + Callout + Gestures)
    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isDrawerVisible else { return }
        for t in touches {
            // 新手指落下：立即提交上一指正在按住的键（系统键盘的 rollover 行为）
            if activeTouch != nil {
                let layerBefore = layerMode
                finishActiveTouch(commit: true)
                // 上一指的提交切换了面板（如符号面板敲空格回到字母）：新手指瞄准的是旧版式，丢弃本次落点
                if layerMode != layerBefore { continue }
            }
            beginTouch(t)
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t), let current = activeKey else { return }
        let pt = t.location(in: self)
        lastTouchPoint = pt

        switch current.kind {
        case .space:
            if !spaceDragged && abs(pt.x - spaceStartX) >= 14 {
                spaceDragged = true
                spaceLastStepX = pt.x
                reloadKeys()
            }
            if spaceDragged {
                let stepPx: CGFloat = 9.0
                let steps = Int((pt.x - spaceLastStepX) / stepPx)
                if steps != 0 {
                    onKeyAction?(.moveCursor(offset: steps))
                    spaceLastStepX += CGFloat(steps) * stepPx
                }
            }
        case .backspace:
            break
        case .letter, .symbol:
            // 在字符键之间滑动：高亮与气泡跟随手指，抬起时提交当前所在的键
            if let target = nearestKey(to: pt), target.isCharacterKey, target.id != current.id {
                activeKeyID = target.id
                showCallout(for: target)
                setNeedsDisplay()
            }
        default:
            // 功能键：手指明显滑出后取消本次触发
            if !current.frame.insetBy(dx: -18, dy: -18).contains(pt) {
                activeKeyID = nil
                setNeedsDisplay()
            }
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        lastTouchPoint = t.location(in: self)
        finishActiveTouch(commit: true)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        finishActiveTouch(commit: false)
    }

    // MARK: - 旁白（VoiceOver）
    // 键位是画出来的，没有真实子视图；这里给每个键一个无障碍元素，旁白才能逐键朗读和触发
    public override var accessibilityElements: [Any]? {
        get {
            if isDrawerVisible { return [drawerContainer] }
            var elements: [Any] = []
            for key in keys where key.kind != .globe {
                let element = KeyAccessibilityElement(accessibilityContainer: self)
                element.accessibilityFrameInContainerSpace = key.frame
                element.accessibilityLabel = spokenLabel(for: key)
                element.accessibilityTraits = .keyboardKey
                let keyID = key.id
                element.onActivate = { [weak self] in self?.activateKey(id: keyID) }
                elements.append(element)
            }
            if !sideColumn.isHidden { elements.append(sideColumn) }
            if !globeButton.isHidden { elements.append(globeButton) }
            return elements
        }
        set { }
    }

    private func spokenLabel(for key: Key) -> String {
        switch key.kind {
        case .shift: return "上档"
        case .backspace: return "删除"
        case .space: return "空格"
        case .returnKey: return returnKeyTitle
        case .secondary: return "中英文切换"
        case .emoji: return "表情"
        case .symbols: return "符号"
        default: return key.label
        }
    }

    private func activateKey(id: String) {
        guard let key = keys.first(where: { $0.id == id }) else { return }
        cancelActiveTouch()
        UIDevice.current.playInputClick()
        if key.kind == .backspace {
            onKeyAction?(.backspace)
            return
        }
        activeKeyID = id
        lastTouchPoint = CGPoint(x: key.frame.midX, y: key.frame.midY)
        finishActiveTouch(commit: true)
    }

    private var activeKey: Key? {
        guard let id = activeKeyID else { return nil }
        return keys.first(where: { $0.id == id })
    }

    private func beginTouch(_ touch: UITouch) {
        let pt = touch.location(in: self)
        guard let key = nearestKey(to: pt), key.kind != .globe else { return }

        activeTouch = touch
        activeKeyID = key.id
        lastTouchPoint = pt
        spaceDragged = false
        longPressFired = false

        UIDevice.current.playInputClick()
        if ClickTypePreferences.shared.hapticEnabled {
            haptic.impactOccurred()
        }

        switch key.kind {
        case .letter, .symbol:
            showCallout(for: key)
        case .backspace:
            onKeyAction?(.backspace)
            startBackspaceRepeat()
        case .space:
            spaceStartX = pt.x
            spaceLastStepX = pt.x
        case .t9Digit, .t9One, .secondary:
            startLongPress(for: key)
        default:
            break
        }
        setNeedsDisplay()
    }

    private func startLongPress(for key: Key) {
        longPressTimer?.invalidate()
        longPressFired = false
        let keyID = key.id
        longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeTouch != nil, self.activeKeyID == keyID, let key = self.activeKey else { return }
                let action: KeyAction
                switch key.kind {
                case .t9Digit(let digit):
                    action = .symbol(String(digit))
                case .t9One:
                    action = .symbol("1")
                case .secondary:
                    guard self.layerMode == .alpha || self.layerMode == .t9 else { return }
                    action = .toggleLayout
                default:
                    return
                }
                // 先标记再派发：派发可能切换面板并重置触摸状态，标记必须在此之前生效
                self.longPressFired = true
                if ClickTypePreferences.shared.hapticEnabled {
                    self.haptic.impactOccurred(intensity: 0.8)
                }
                self.onKeyAction?(action)
            }
        }
    }

    private func finishActiveTouch(commit: Bool) {
        stopBackspaceRepeat()
        longPressTimer?.invalidate()
        longPressTimer = nil
        let consumedByLongPress = longPressFired
        longPressFired = false
        callout.isHidden = true

        let key = activeKey
        let pt = lastTouchPoint
        let wasDragged = spaceDragged
        let hadTouch = activeTouch != nil

        activeTouch = nil
        activeKeyID = nil
        spaceDragged = false
        if wasDragged {
            rebuildKeys()
        }
        if hadTouch {
            setNeedsDisplay()
        }

        guard commit, let key, !consumedByLongPress else { return }

        switch key.kind {
        case .letter(let ch):
            // 将触点归一化到 3 行 26 键平面 [0, 1] x [0, 1]，供引擎做二维高斯容错
            let m = currentMetrics()
            let planeW = max(1, bounds.width - m.sidePad * 2)
            let planeH = m.keyH * 3 + m.vGap * 2
            let normX = Float(max(0, min(1, (pt.x - m.sidePad) / planeW)))
            let normY = Float(max(0, min(1, (pt.y - m.topPad) / planeH)))
            let keyW = Float(key.frame.width / planeW)
            onKeyAction?(.letter(ch, normX: normX, normY: normY, keyW: keyW, keyH: 0.333))
        case .symbol(let sym):
            onKeyAction?(.symbol(sym))
        case .space:
            if !wasDragged {
                onKeyAction?(.space)
            }
        case .shift: onKeyAction?(.shift)
        case .layerToggle: onKeyAction?(.toggle123)
        case .secondary: onKeyAction?(.secondaryMode)
        case .moreSymbols: onKeyAction?(.toggleMoreSymbols)
        case .returnKey:
            if returnKeyEnabled {
                onKeyAction?(.returnKey)
            }
        case .t9Digit(let digit): onKeyAction?(.t9Key(digit))
        case .t9One: onKeyAction?(.t9One)
        case .clear: onKeyAction?(.clearComposition)
        case .emoji: onKeyAction?(.openEmoji)
        case .symbols: onKeyAction?(.openSymbols)
        case .back: onKeyAction?(.backToLetters)
        case .padSymbol(let sym): onKeyAction?(.symbol(sym))
        case .backspace, .globe:
            break
        }
    }

    /// 最近键命中：键帽之间的空隙归属距离最近的键，四周边缘同样可点
    private func nearestKey(to pt: CGPoint) -> Key? {
        var best: Key?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for key in keys {
            let dx = max(key.frame.minX - pt.x, 0, pt.x - key.frame.maxX)
            let dy = max(key.frame.minY - pt.y, 0, pt.y - key.frame.maxY)
            let dist = dx * dx + dy * dy
            if dist < bestDist {
                bestDist = dist
                best = key
            }
        }
        // 超过 26pt 视为未命中任何键（例如表情面板第三行的空位）
        return bestDist <= 26 * 26 ? best : nil
    }

    private func showCallout(for key: Key) {
        guard key.isCharacterKey else {
            callout.isHidden = true
            return
        }
        let m = currentMetrics()
        let rise = min(m.compact ? 42 : 50, key.frame.minY + calloutHeadroom - 2)
        let font: UIFont = key.style == .plain
            ? .systemFont(ofSize: 30)
            : theme.font(ofSize: m.compact ? 26 : 32)
        callout.present(
            keyFrame: key.frame,
            containerWidth: bounds.width,
            rise: rise,
            keyRadius: m.compact ? min(theme.keyCornerRadius, 6) : theme.keyCornerRadius,
            text: key.label,
            font: font
        )
        bringSubviewToFront(callout)
    }

    // MARK: - Backspace Auto-Repeat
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
        // 仅当退格键仍被按住时继续连发
        guard activeTouch != nil, activeKeyID == "fn:backspace" else { return }
        let interval: TimeInterval = backspaceTicks > 10 ? 0.032 : 0.060
        backspaceRepeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeTouch != nil, self.activeKeyID == "fn:backspace" else { return }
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

/// 系统键盘风格的按键放大气泡：上方圆角头部通过平滑曲线收束到键帽本体
@MainActor
/// 画布上单个键位的无障碍元素：旁白双击时触发对应按键
private final class KeyAccessibilityElement: UIAccessibilityElement {
    var onActivate: (() -> Void)?

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }
}

final class KeyCalloutView: UIView {
    private let shape = CAShapeLayer()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear

        // 纯平：气泡不带投影，靠 0.5pt 细线和明度差从键盘上分出来
        shape.lineWidth = 0.5
        layer.addSublayer(shape)

        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(theme: ClickTypeTheme) {
        shape.fillColor = theme.calloutFill.cgColor
        shape.strokeColor = theme.separator.cgColor
        label.textColor = theme.keyText
    }

    func present(keyFrame: CGRect, containerWidth: CGFloat, rise: CGFloat, keyRadius: CGFloat, text: String, font: UIFont) {
        let neck: CGFloat = 8
        let headH = max(24, rise - neck)
        let headW = keyFrame.width + 26
        // 头部水平居中于键帽，但不超出键盘左右边界
        let headX = min(max(2, keyFrame.midX - headW / 2), max(2, containerWidth - 2 - headW))
        let originX = min(headX, keyFrame.minX)
        let maxX = max(headX + headW, keyFrame.maxX)
        let originY = keyFrame.minY - neck - headH

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = CGRect(x: originX, y: originY, width: maxX - originX, height: headH + neck + keyFrame.height)

        let head = CGRect(x: headX - originX, y: 0, width: headW, height: headH)
        let body = CGRect(x: keyFrame.minX - originX, y: headH + neck, width: keyFrame.width, height: keyFrame.height)
        let r: CGFloat = 9
        let kr = min(keyRadius, body.height / 2)
        let midY = head.maxY + neck / 2

        let p = UIBezierPath()
        p.move(to: CGPoint(x: head.minX + r, y: head.minY))
        p.addLine(to: CGPoint(x: head.maxX - r, y: head.minY))
        p.addQuadCurve(to: CGPoint(x: head.maxX, y: head.minY + r), controlPoint: CGPoint(x: head.maxX, y: head.minY))
        p.addLine(to: CGPoint(x: head.maxX, y: head.maxY - r))
        p.addCurve(to: CGPoint(x: body.maxX, y: body.minY + 2),
                   controlPoint1: CGPoint(x: head.maxX, y: midY),
                   controlPoint2: CGPoint(x: body.maxX, y: midY))
        p.addLine(to: CGPoint(x: body.maxX, y: body.maxY - kr))
        p.addQuadCurve(to: CGPoint(x: body.maxX - kr, y: body.maxY), controlPoint: CGPoint(x: body.maxX, y: body.maxY))
        p.addLine(to: CGPoint(x: body.minX + kr, y: body.maxY))
        p.addQuadCurve(to: CGPoint(x: body.minX, y: body.maxY - kr), controlPoint: CGPoint(x: body.minX, y: body.maxY))
        p.addLine(to: CGPoint(x: body.minX, y: body.minY + 2))
        p.addCurve(to: CGPoint(x: head.minX, y: head.maxY - r),
                   controlPoint1: CGPoint(x: body.minX, y: midY),
                   controlPoint2: CGPoint(x: head.minX, y: midY))
        p.addLine(to: CGPoint(x: head.minX, y: head.minY + r))
        p.addQuadCurve(to: CGPoint(x: head.minX + r, y: head.minY), controlPoint: CGPoint(x: head.minX, y: head.minY))
        p.close()

        shape.frame = bounds
        shape.path = p.cgPath

        label.font = font
        label.text = text
        label.frame = head.insetBy(dx: 4, dy: 0)
        isHidden = false
        CATransaction.commit()
    }
}

/// 九键左侧栏：可上下滑动的音节选项 / 常用标点列表，风格与功能键一致
@MainActor
final class T9SideColumnView: UIView {
    var onSelect: ((Int, String) -> Void)?
    var cornerRadius: CGFloat = 8 {
        didSet { layer.cornerRadius = cornerRadius }
    }

    private let scrollView = UIScrollView()
    private var buttons: [UIButton] = []
    private var items: [String] = []
    private var monospaced = false
    private var theme = ClickTypeTheme.resolve(id: .carbon, dark: true)

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerCurve = .continuous
        clipsToBounds = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.delaysContentTouches = false
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(theme: ClickTypeTheme) {
        self.theme = theme
        backgroundColor = theme.functionKeyFill
        layer.borderWidth = theme.keyStrokeWidth
        layer.borderColor = theme.keyStroke.cgColor
        rebuild()
    }

    func setItems(_ newItems: [String], monospaced: Bool) {
        guard newItems != items || monospaced != self.monospaced else { return }
        items = newItems
        self.monospaced = monospaced
        rebuild()
        scrollView.setContentOffset(.zero, animated: false)
    }

    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll(keepingCapacity: true)
        for (idx, text) in items.enumerated() {
            var config = UIButton.Configuration.plain()
            var title = AttributedString(text)
            // 侧栏约 56pt 宽：长音节（zhuang 等）按长度收字号，避免被裁切
            let optionSize: CGFloat = text.count >= 6 ? 12.5 : (text.count == 5 ? 14 : 16)
            title.font = monospaced
                ? theme.font(ofSize: optionSize, weight: .medium)
                : theme.font(ofSize: 19)
            title.foregroundColor = theme.functionKeyText
            config.attributedTitle = title
            config.titleLineBreakMode = .byClipping
            config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2)
            config.background.backgroundColor = .clear
            let btn = UIButton(configuration: config)
            btn.configurationUpdateHandler = { [weak self] button in
                guard let self else { return }
                var c = button.configuration
                c?.background.backgroundColor = button.isHighlighted ? self.theme.functionKeyPressedFill : .clear
                button.configuration = c
            }
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.6
            btn.tag = idx
            btn.accessibilityLabel = text
            btn.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            scrollView.addSubview(btn)
            buttons.append(btn)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        // 竖屏每项 44pt（点按热区下限），横屏键盘矮，退到一屏 4 项但不低于 32pt
        let rowH = bounds.height >= 140 ? CGFloat(44) : max(32, floor(bounds.height / 4))
        for (idx, btn) in buttons.enumerated() {
            btn.frame = CGRect(x: 0, y: CGFloat(idx) * rowH, width: bounds.width, height: rowH)
        }
        scrollView.contentSize = CGSize(width: bounds.width, height: CGFloat(buttons.count) * rowH)
    }

    @objc private func handleTap(_ sender: UIButton) {
        guard sender.tag < items.count else { return }
        onSelect?(sender.tag, items[sender.tag])
    }
}

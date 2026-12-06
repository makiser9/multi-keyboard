import UIKit

/// 极轻量原生绘制 26 键 + 123 符号 + Emoji 面板 + 候选展开网格（零重型 AutoLayout 开销，扩展自身 Dirty RAM < 3 MB）
@MainActor
public final class ClickTypeCanvasView: UIView {

    public enum LayerMode {
        case alpha
        case numbers(moreSymbols: Bool)
        case emoji
    }

    public enum KeyAction {
        case letter(Character, normX: Float, normY: Float, keyW: Float, keyH: Float)
        case symbol(String, autoReturnAlpha: Bool)
        case shift
        case backspace
        case toggle123
        case secondaryMode
        case toggleMoreSymbols
        case space
        case moveCursor(offset: Int)
        case returnKey
    }

    public var onKeyAction: ((KeyAction) -> Void)?
    public var onSelectGridCandidate: ((Int) -> Void)?
    public var onCloseDrawer: (() -> Void)?

    public private(set) var layerMode: LayerMode = .alpha
    public var isEnglish: Bool = false { didSet { setNeedsDisplay(); rebuildKeySpec() } }
    public var isShift: Bool = false { didSet { setNeedsDisplay(); rebuildKeySpec() } }
    public var isShuangpin: Bool = false { didSet { setNeedsDisplay(); rebuildKeySpec() } }
    public var returnKeyTitle: String = "换行" { didSet { setNeedsDisplay(); rebuildKeySpec() } }

    private struct KeySpec {
        let id: String
        let label: String
        let frame: CGRect
        let isFunctional: Bool
        let isPrimaryReturn: Bool
    }

    private var keySpecs: [KeySpec] = []
    private var activeKeyID: String?
    private var isDark: Bool = false

    // 按键气泡放大预览
    private let calloutBubble = UILabel()
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    // 长按退格 350ms -> 60ms -> 32ms 连续加速定时器
    private var backspaceDelayTimer: Timer?
    private var backspaceRepeatTimer: Timer?
    private var backspaceTicks: Int = 0

    // 空格键左右拖动实时移动光标状态
    private var isTrackingSpace: Bool = false
    private var spaceDragged: Bool = false
    private var spaceStartX: CGFloat = 0
    private var spaceLastStepX: CGFloat = 0

    // 覆盖式候选展开网格抽屉（不改变 4 行键位高度）
    private let drawerContainer = UIView()
    private let filterSeg = UISegmentedControl(items: ["全部", "单字", "词组"])
    private let collapseBtn = UIButton(type: .system)
    private let drawerScroll = UIScrollView()
    private var drawerCandidates: [ClickTypeCandidate] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        isOpaque = true

        calloutBubble.font = .systemFont(ofSize: 22, weight: .medium)
        calloutBubble.textAlignment = .center
        calloutBubble.layer.cornerRadius = 11
        calloutBubble.layer.masksToBounds = false
        calloutBubble.layer.shadowColor = UIColor.black.cgColor
        calloutBubble.layer.shadowOpacity = 0.16
        calloutBubble.layer.shadowOffset = CGSize(width: 0, height: 3)
        calloutBubble.layer.shadowRadius = 6
        calloutBubble.isHidden = true
        addSubview(calloutBubble)

        setupDrawerOverlay()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupDrawerOverlay() {
        drawerContainer.isHidden = true
        addSubview(drawerContainer)

        filterSeg.selectedSegmentIndex = 0
        filterSeg.addTarget(self, action: #selector(handleFilterChanged), for: .valueChanged)
        drawerContainer.addSubview(filterSeg)

        collapseBtn.setTitle("收起 ↑", for: .normal)
        collapseBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        collapseBtn.addTarget(self, action: #selector(handleCollapseTap), for: .touchUpInside)
        drawerContainer.addSubview(collapseBtn)

        drawerContainer.addSubview(drawerScroll)
    }

    public func setLayerMode(_ mode: LayerMode) {
        self.layerMode = mode
        rebuildKeySpec()
        setNeedsDisplay()
    }

    public func applyTheme(dark: Bool) {
        self.isDark = dark
        backgroundColor = ClickTypePalette.keyboardBackground(dark: dark)
        drawerContainer.backgroundColor = ClickTypePalette.keyboardBackground(dark: dark)
        collapseBtn.setTitleColor(ClickTypePalette.keyForeground(dark: dark), for: .normal)
        calloutBubble.backgroundColor = ClickTypePalette.popupBackground(dark: dark)
        calloutBubble.textColor = ClickTypePalette.keyForeground(dark: dark)
        setNeedsDisplay()
    }

    public func showCandidateDrawer(_ show: Bool, candidates: [ClickTypeCandidate]) {
        self.drawerCandidates = candidates
        drawerContainer.isHidden = !show
        if show {
            filterSeg.selectedSegmentIndex = 0
            reloadDrawerGrid()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        rebuildKeySpec()
        drawerContainer.frame = bounds
        filterSeg.frame = CGRect(x: 8, y: 4, width: 168, height: 26)
        collapseBtn.frame = CGRect(x: bounds.width - 66, y: 4, width: 58, height: 26)
        drawerScroll.frame = CGRect(x: 8, y: 36, width: max(0, bounds.width - 16), height: max(0, bounds.height - 40))
        if !drawerContainer.isHidden {
            reloadDrawerGrid()
        }
    }

    private func reloadDrawerGrid() {
        drawerScroll.subviews.forEach { $0.removeFromSuperview() }
        let mode = filterSeg.selectedSegmentIndex
        let filtered = drawerCandidates.filter { c in
            if mode == 1 { return c.word.count == 1 }
            if mode == 2 { return c.word.count > 1 }
            return true
        }

        let cols = 4
        let gap: CGFloat = 6
        let cellW = max(40, (drawerScroll.bounds.width - CGFloat(cols - 1) * gap) / CGFloat(cols))
        let cellH: CGFloat = 36

        var col = 0
        var row = 0
        for cand in filtered {
            let span = cand.word.count >= 4 ? 2 : 1
            if col + span > cols {
                col = 0
                row += 1
            }
            let btn = UIButton(type: .system)
            btn.tag = cand.id
            btn.frame = CGRect(
                x: CGFloat(col) * (cellW + gap),
                y: CGFloat(row) * (cellH + gap),
                width: cellW * CGFloat(span) + CGFloat(span - 1) * gap,
                height: cellH
            )
            btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
            btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            btn.setTitle(cand.word, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .regular)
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
        drawerScroll.contentSize = CGSize(width: drawerScroll.bounds.width, height: CGFloat(totalRows) * (cellH + gap))
    }

    @objc private func handleFilterChanged() {
        reloadDrawerGrid()
    }

    @objc private func handleCollapseTap() {
        onCloseDrawer?()
    }

    @objc private func handleDrawerCandTap(_ sender: UIButton) {
        onSelectGridCandidate?(sender.tag)
    }

    private func rebuildKeySpec() {
        let w = bounds.width
        guard w > 40 else { return }
        var specs: [KeySpec] = []

        let sidePad: CGFloat = 6
        let hGap: CGFloat = 5
        let vGap: CGFloat = 7
        let keyH: CGFloat = 42
        let usableW = w - sidePad * 2

        switch layerMode {
        case .alpha:
            let rows: [[String]] = [
                ["q","w","e","r","t","y","u","i","o","p"],
                ["a","s","d","f","g","h","j","k","l"],
                ["z","x","c","v","b","n","m"]
            ]
            // Row 1 (10 keys)
            let w1 = (usableW - 9 * hGap) / 10
            for (i, k) in rows[0].enumerated() {
                let lbl = (isEnglish && isShift) ? k.uppercased() : k
                specs.append(KeySpec(id: "alpha:\(k)", label: lbl,
                                     frame: CGRect(x: sidePad + CGFloat(i) * (w1 + hGap), y: 4, width: w1, height: keyH),
                                     isFunctional: false, isPrimaryReturn: false))
            }
            // Row 2 (9 keys, 14pt horizontal inset)
            let inset2: CGFloat = 14
            let w2 = (usableW - inset2 * 2 - 8 * hGap) / 9
            for (i, k) in rows[1].enumerated() {
                let lbl = (isEnglish && isShift) ? k.uppercased() : k
                specs.append(KeySpec(id: "alpha:\(k)", label: lbl,
                                     frame: CGRect(x: sidePad + inset2 + CGFloat(i) * (w2 + hGap), y: 4 + keyH + vGap, width: w2, height: keyH),
                                     isFunctional: false, isPrimaryReturn: false))
            }
            // Row 3: Shift (42) + 7 letters + Backspace (42)
            let y3 = 4 + (keyH + vGap) * 2
            let fnW: CGFloat = 42
            specs.append(KeySpec(id: "fn:shift", label: "⇧",
                                 frame: CGRect(x: sidePad, y: y3, width: fnW, height: keyH),
                                 isFunctional: true, isPrimaryReturn: isEnglish && isShift))
            let midW = usableW - fnW * 2 - hGap * 2
            let w3 = (midW - 6 * hGap) / 7
            let x3Start = sidePad + fnW + hGap
            for (i, k) in rows[2].enumerated() {
                let lbl = (isEnglish && isShift) ? k.uppercased() : k
                specs.append(KeySpec(id: "alpha:\(k)", label: lbl,
                                     frame: CGRect(x: x3Start + CGFloat(i) * (w3 + hGap), y: y3, width: w3, height: keyH),
                                     isFunctional: false, isPrimaryReturn: false))
            }
            specs.append(KeySpec(id: "fn:backspace", label: "⌫",
                                 frame: CGRect(x: w - sidePad - fnW, y: y3, width: fnW, height: keyH),
                                 isFunctional: true, isPrimaryReturn: false))

        case .numbers(let more):
            let r1 = more ? ["【","】","《","》","#","%","^","*","+","="] : ["1","2","3","4","5","6","7","8","9","0"]
            let r2 = more ? ["_","\\","|","～","<",">","€","£","°","•"]
                          : (isEnglish ? ["-","/",":",";","(",")","$","&","@","\""]
                                       : ["—","/","：","；","（","）","¥","@","“","”"])
            let r3 = more ? ["「","」","『","』","±","×","÷"]
                          : (isEnglish ? [".",",","?","!","'","#","*"]
                                       : ["、","？","！","·","…","‘","’"])
            let w10 = (usableW - 9 * hGap) / 10
            for (i, s) in r1.enumerated() {
                specs.append(KeySpec(id: "sym:\(s)", label: s,
                                     frame: CGRect(x: sidePad + CGFloat(i) * (w10 + hGap), y: 4, width: w10, height: keyH),
                                     isFunctional: false, isPrimaryReturn: false))
            }
            for (i, s) in r2.enumerated() {
                specs.append(KeySpec(id: "sym:\(s)", label: s,
                                     frame: CGRect(x: sidePad + CGFloat(i) * (w10 + hGap), y: 4 + keyH + vGap, width: w10, height: keyH),
                                     isFunctional: false, isPrimaryReturn: false))
            }
            let y3 = 4 + (keyH + vGap) * 2
            let fnW: CGFloat = 42
            specs.append(KeySpec(id: "fn:moreSym", label: more ? "123" : "#+=",
                                 frame: CGRect(x: sidePad, y: y3, width: fnW, height: keyH),
                                 isFunctional: true, isPrimaryReturn: false))
            let midW = usableW - fnW * 2 - hGap * 2
            let w7 = (midW - 6 * hGap) / 7
            let x3Start = sidePad + fnW + hGap
            for (i, s) in r3.enumerated() {
                specs.append(KeySpec(id: "sym:\(s)", label: s,
                                     frame: CGRect(x: x3Start + CGFloat(i) * (w7 + hGap), y: y3, width: w7, height: keyH),
                                     isFunctional: false, isPrimaryReturn: false))
            }
            specs.append(KeySpec(id: "fn:backspace", label: "⌫",
                                 frame: CGRect(x: w - sidePad - fnW, y: y3, width: fnW, height: keyH),
                                 isFunctional: true, isPrimaryReturn: false))

        case .emoji:
            let emojis = [
                ["😀","😂","🥹","😊","😉","😍","🤔","😎"],
                ["👍","👏","🙏","🎉","🔥","✨","💡","🚀"],
                ["✅","🔒","📱","⌨️","❤️","⭐","☕","🍀"]
            ]
            let w8 = (usableW - 7 * hGap) / 8
            for (rIdx, rowArr) in emojis.enumerated() {
                let ry = 4 + CGFloat(rIdx) * (keyH + vGap)
                for (cIdx, em) in rowArr.enumerated() {
                    specs.append(KeySpec(id: "sym:\(em)", label: em,
                                         frame: CGRect(x: sidePad + CGFloat(cIdx) * (w8 + hGap), y: ry, width: w8, height: keyH),
                                         isFunctional: false, isPrimaryReturn: false))
                }
            }
        }

        // Shared Row 4: [123/ABC] [中/英 or ☺] [，] [ClickType · 空格] [。] [换行/搜索/发送]
        let y4 = 4 + (keyH + vGap) * 3
        let wMode: CGFloat = 40
        let wLang: CGFloat = 44
        let wPunct: CGFloat = 33
        let wRet: CGFloat = 62
        let wSpace = max(60, usableW - wMode - wLang - wPunct * 2 - wRet - hGap * 5)

        let modeLbl: String = {
            if case .alpha = layerMode { return "123" }
            return "ABC"
        }()
        let secLbl: String = {
            switch layerMode {
            case .alpha: return isEnglish ? "EN" : (isShuangpin ? "双/英" : "中/英")
            case .numbers: return "☺"
            case .emoji: return "123"
            }
        }()
        let spaceLbl = isTrackingSpace && spaceDragged
            ? "◀ 滑动移动光标 ▶"
            : (isEnglish ? "ClickType · Space" : (isShuangpin ? "ClickType · 小鹤双拼" : "ClickType · 空格"))

        var curX = sidePad
        specs.append(KeySpec(id: "fn:123", label: modeLbl, frame: CGRect(x: curX, y: y4, width: wMode, height: keyH), isFunctional: true, isPrimaryReturn: false))
        curX += wMode + hGap
        specs.append(KeySpec(id: "fn:sec", label: secLbl, frame: CGRect(x: curX, y: y4, width: wLang, height: keyH), isFunctional: true, isPrimaryReturn: false))
        curX += wLang + hGap
        let comma = isEnglish ? "," : "，"
        specs.append(KeySpec(id: "sym:\(comma)", label: comma, frame: CGRect(x: curX, y: y4, width: wPunct, height: keyH), isFunctional: false, isPrimaryReturn: false))
        curX += wPunct + hGap
        specs.append(KeySpec(id: "fn:space", label: spaceLbl, frame: CGRect(x: curX, y: y4, width: wSpace, height: keyH), isFunctional: false, isPrimaryReturn: false))
        curX += wSpace + hGap
        let period = isEnglish ? "." : "。"
        specs.append(KeySpec(id: "sym:\(period)", label: period, frame: CGRect(x: curX, y: y4, width: wPunct, height: keyH), isFunctional: false, isPrimaryReturn: false))
        curX += wPunct + hGap
        specs.append(KeySpec(id: "fn:return", label: returnKeyTitle, frame: CGRect(x: curX, y: y4, width: wRet, height: keyH), isFunctional: true, isPrimaryReturn: true))

        self.keySpecs = specs
    }

    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(ClickTypePalette.keyboardBackground(dark: isDark).cgColor)
        ctx.fill(rect)

        for spec in keySpecs {
            let isPressed = (spec.id == activeKeyID)
            let drawFrame = isPressed ? spec.frame.insetBy(dx: 1.0, dy: 1.0) : spec.frame
            let path = UIBezierPath(roundedRect: drawFrame, cornerRadius: 7.0)

            // 1pt bottom keycap shadow matching `shadow-[0_1px_0_rgba(0,0,0,0.18)]`
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 0,
                          color: UIColor(white: 0, alpha: isDark ? 0.5 : 0.18).cgColor)
            let fill: UIColor = {
                if spec.isPrimaryReturn {
                    return ClickTypePalette.returnKeyBackground(dark: isDark)
                } else if spec.isFunctional {
                    return ClickTypePalette.funcKeyBackground(dark: isDark)
                } else {
                    return ClickTypePalette.letterKeyBackground(dark: isDark)
                }
            }()
            ctx.setFillColor(fill.cgColor)
            path.fill()
            ctx.restoreGState()

            let fg: UIColor = {
                if spec.isPrimaryReturn {
                    return ClickTypePalette.returnKeyForeground(dark: isDark)
                } else if spec.id == "fn:space" {
                    return ClickTypePalette.mutedForeground(dark: isDark)
                } else {
                    return ClickTypePalette.keyForeground(dark: isDark)
                }
            }()
            let fontSize: CGFloat = spec.id.hasPrefix("alpha:") ? 18 : (spec.isFunctional || spec.id == "fn:space" ? 13 : 16)
            let fontWeight: UIFont.Weight = (spec.isFunctional || spec.id == "fn:space") ? .medium : .regular
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: fontWeight),
                .foregroundColor: fg
            ]
            let size = (spec.label as NSString).size(withAttributes: attrs)
            let textPt = CGPoint(
                x: drawFrame.midX - size.width / 2,
                y: drawFrame.midY - size.height / 2
            )
            (spec.label as NSString).draw(at: textPt, withAttributes: attrs)
        }
    }

    // MARK: - Touch Handling (Normalized 2D Gaussian Coordinates + Callout + Gestures)
    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawerContainer.isHidden, let t = touches.first else { return }
        let pt = t.location(in: self)
        guard let spec = hitTestKey(at: pt) else { return }

        activeKeyID = spec.id
        if ClickTypePreferences.shared.hapticEnabled {
            haptic.impactOccurred()
        }

        if spec.id.hasPrefix("alpha:") || (spec.id.hasPrefix("sym:") && spec.frame.minY < 140) {
            calloutBubble.text = spec.label
            calloutBubble.frame = CGRect(x: spec.frame.midX - 22, y: spec.frame.minY - 54, width: 44, height: 48)
            calloutBubble.isHidden = false
        }

        if spec.id == "fn:backspace" {
            onKeyAction?(.backspace)
            startBackspaceRepeat()
        } else if spec.id == "fn:space" {
            isTrackingSpace = true
            spaceDragged = false
            spaceStartX = pt.x
            spaceLastStepX = pt.x
        }
        setNeedsDisplay()
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawerContainer.isHidden, let t = touches.first else { return }
        let pt = t.location(in: self)

        if isTrackingSpace {
            if !spaceDragged && abs(pt.x - spaceStartX) >= 6 {
                spaceDragged = true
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
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopBackspaceRepeat()
        calloutBubble.isHidden = true
        guard drawerContainer.isHidden, let t = touches.first else {
            resetTouchState()
            return
        }

        let pt = t.location(in: self)
        if isTrackingSpace {
            let wasDragged = spaceDragged
            resetTouchState()
            if !wasDragged {
                onKeyAction?(.space)
            }
            return
        }

        let spec = hitTestKey(at: pt) ?? keySpecs.first(where: { $0.id == activeKeyID })
        resetTouchState()
        guard let spec else { return }

        if spec.id.hasPrefix("alpha:"), let ch = spec.id.dropFirst(6).first {
            // Normalize touch coordinates across the 3-row 26-key plane [0, 1] x [0, 1]
            let alphaPlaneH: CGFloat = 42 * 3 + 7 * 2
            let sidePad: CGFloat = 6
            let normX = Float(max(0, min(1, (pt.x - sidePad) / max(1, bounds.width - sidePad * 2))))
            let normY = Float(max(0, min(1, (pt.y - 4) / alphaPlaneH)))
            let keyW = Float(spec.frame.width / max(1, bounds.width - sidePad * 2))
            onKeyAction?(.letter(ch, normX: normX, normY: normY, keyW: keyW, keyH: 0.333))
        } else if spec.id.hasPrefix("sym:") {
            let sym = String(spec.id.dropFirst(4))
            let isDigit = sym.count == 1 && ("0"..."9").contains(sym)
            let isBottomPunct = spec.frame.minY > 140
            onKeyAction?(.symbol(sym, autoReturnAlpha: !isDigit && !isBottomPunct))
        } else {
            switch spec.id {
            case "fn:shift": onKeyAction?(.shift)
            case "fn:123": onKeyAction?(.toggle123)
            case "fn:sec": onKeyAction?(.secondaryMode)
            case "fn:moreSym": onKeyAction?(.toggleMoreSymbols)
            case "fn:return": onKeyAction?(.returnKey)
            default: break
            }
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopBackspaceRepeat()
        calloutBubble.isHidden = true
        resetTouchState()
    }

    private func resetTouchState() {
        activeKeyID = nil
        isTrackingSpace = false
        spaceDragged = false
        rebuildKeySpec()
        setNeedsDisplay()
    }

    private func hitTestKey(at pt: CGPoint) -> KeySpec? {
        if let exact = keySpecs.first(where: { $0.frame.insetBy(dx: -2.5, dy: -3.5).contains(pt) }) {
            return exact
        }
        return nil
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

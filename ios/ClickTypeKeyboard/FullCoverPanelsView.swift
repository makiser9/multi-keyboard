import UIKit

/// 覆盖 `top_dynamic_bar + main_key_grid` 的零模态 1 帧硬切全屏功能面板组（严格对齐微信输入法面板规范，配色保持素白/墨黑 Zinc 体系）
@MainActor
public final class FullCoverPanelsView: UIView {

    public enum PanelKind: Equatable {
        case none
        case emoji
        case mainMenu
        case keyboardSelector
        case multilingualSelector
        case symbols
        case clipboard
        case frequentPhrases
        case voiceRecorder(memoMode: Bool)
        case toolbarCustomizer
    }

    public var onCloseToKeyboard: (() -> Void)?
    public var onInsertText: ((String) -> Void)?
    public var onBackspace: (() -> Void)?
    public var onSelectKeyboardMode: ((ClickTypeKeyboardMode, Bool) -> Void)? // (mode, handwritingLookup)
    public var onToggleVoiceRecording: (() -> Void)?
    public var onSetVoiceLocale: ((String) -> Void)?
    public var onToolbarConfigChanged: (() -> Void)?
    public var onThemeToggled: (() -> Void)?
    public var onEnginePrefsChanged: (() -> Void)?

    public private(set) var activePanel: PanelKind = .none
    public var allowPasteboardRead: Bool = false

    private var isDark: Bool = false
    private var emojiCategoryIndex: Int = 1 // Default to `faces` ("表情符号与人物")
    private var symbolCategoryIndex: Int = 0
    private var menuPageIndex: Int = 0

    // Voice recorder live state
    private var isVoiceListening: Bool = false
    private var voiceStatusText: String = "轻点下方按钮开始免跳转端侧录音转文字"
    private var voiceLiveTranscript: String = ""
    private var voiceLocaleID: String = "zh-CN"
    private var voiceRms: Float = 0

    // Hold-to-repeat backspace timers for Emoji/Symbols panels
    private var repeatDelayTimer: Timer?
    private var repeatTickTimer: Timer?

    private let contentRoot = UIView()
    private var liveWaveBars: [UIView] = []
    private weak var liveVoiceStatusLabel: UILabel?
    private weak var liveVoiceTranscriptLabel: UILabel?
    private weak var liveVoiceActionButton: UIButton?
    private weak var emojiTitleLabel: UILabel?
    private weak var emojiPageScroll: UIScrollView?
    private var emojiTabButtons: [UIButton] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        addSubview(contentRoot)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if contentRoot.frame != bounds {
            contentRoot.frame = bounds
            if activePanel != .none {
                rebuildPanelUI()
            }
        }
    }

    public func applyTheme(dark: Bool) {
        self.isDark = dark
        backgroundColor = ClickTypePalette.keyboardBackground(dark: dark)
        contentRoot.backgroundColor = ClickTypePalette.keyboardBackground(dark: dark)
        if activePanel != .none {
            rebuildPanelUI()
        }
    }

    public func showPanel(_ kind: PanelKind) {
        stopBackspaceRepeat()
        self.activePanel = kind
        if kind == .none {
            isHidden = true
            clearContentRoot()
            return
        }
        isHidden = false
        contentRoot.frame = bounds
        rebuildPanelUI()
    }

    public func updateVoiceRecorderUI(isListening: Bool, status: String, transcript: String? = nil, rms: Float = 0, localeID: String? = nil) {
        self.isVoiceListening = isListening
        self.voiceStatusText = status
        if let transcript {
            self.voiceLiveTranscript = transcript
        }
        if let localeID {
            self.voiceLocaleID = localeID
        }
        self.voiceRms = rms

        guard case .voiceRecorder = activePanel else { return }
        liveVoiceStatusLabel?.text = status
        if let t = transcript, !t.isEmpty {
            liveVoiceTranscriptLabel?.text = t
        }
        liveVoiceActionButton?.setTitle(isListening ? "停止录音" : "开始说话", for: .normal)

        let clamped = CGFloat(min(1.0, max(0.08, rms * 9.0)))
        let profile: [CGFloat] = [0.35, 0.55, 0.75, 0.95, 0.65, 1.0, 0.82, 0.58, 0.9, 0.7, 0.48, 0.32]
        for (i, bar) in liveWaveBars.enumerated() {
            let h = isListening ? max(5, 30 * clamped * profile[i % profile.count]) : 5
            let midY = bar.center.y
            bar.frame.size.height = h
            bar.center.y = midY
        }
    }

    private func clearContentRoot() {
        liveWaveBars.removeAll()
        emojiTabButtons.removeAll()
        contentRoot.subviews.forEach { $0.removeFromSuperview() }
    }

    private func rebuildPanelUI() {
        clearContentRoot()
        guard bounds.width > 40, bounds.height > 80 else { return }

        switch activePanel {
        case .none:
            break
        case .emoji:
            buildEmojiPanel()
        case .mainMenu:
            buildMainFeatureMenu()
        case .keyboardSelector:
            buildKeyboardSelectorSubmenu()
        case .multilingualSelector:
            buildMultilingualSubmenu()
        case .symbols:
            buildSymbolsPanel()
        case .clipboard:
            buildClipboardOrPhrasesPanel(isClipboard: true)
        case .frequentPhrases:
            buildClipboardOrPhrasesPanel(isClipboard: false)
        case .voiceRecorder(let memoMode):
            buildVoiceRecorderPanel(memoMode: memoMode)
        case .toolbarCustomizer:
            buildToolbarCustomizerPanel()
        }
    }

    // MARK: - 1. 8x5 Horizontal Paged Emoji Panel (`emoji_panel`)
    private func buildEmojiPanel() {
        let w = bounds.width
        let h = bounds.height
        let cats = ClickTypeEmojiCatalog.categories(recent: ClickTypePreferences.shared.recentEmojis)
        let safeIdx = max(0, min(cats.count - 1, emojiCategoryIndex))
        let cat = cats[safeIdx]

        // Header (32pt)
        let headerH: CGFloat = 32
        let titleLbl = UILabel(frame: CGRect(x: 12, y: 2, width: w - 120, height: headerH))
        titleLbl.text = cat.title
        titleLbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLbl.textColor = ClickTypePalette.mutedForeground(dark: isDark)
        contentRoot.addSubview(titleLbl)
        self.emojiTitleLabel = titleLbl

        let kaomojiBtn = UIButton(type: .system)
        kaomojiBtn.frame = CGRect(x: w - 96, y: 4, width: 86, height: 24)
        kaomojiBtn.setTitle("✨ 颜文字", for: .normal)
        kaomojiBtn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
        kaomojiBtn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
        kaomojiBtn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
        kaomojiBtn.layer.cornerRadius = 12
        kaomojiBtn.addTarget(self, action: #selector(handleSwitchToKaomojiCat), for: .touchUpInside)
        contentRoot.addSubview(kaomojiBtn)

        // Footer Nav (40pt): Left Back `←` + 8 Category Tabs + Right `⌫`
        let footerH: CGFloat = 40
        let footerY = h - footerH
        let backBtn = UIButton(type: .system)
        backBtn.frame = CGRect(x: 8, y: footerY + 4, width: 46, height: 32)
        if let kbImg = UIImage(systemName: "keyboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)) {
            backBtn.setImage(kbImg, for: .normal)
        } else {
            backBtn.setTitle("ABC", for: .normal)
        }
        backBtn.tintColor = ClickTypePalette.returnKeyForeground(dark: isDark)
        backBtn.backgroundColor = ClickTypePalette.returnKeyBackground(dark: isDark)
        backBtn.setTitleColor(ClickTypePalette.returnKeyForeground(dark: isDark), for: .normal)
        backBtn.layer.cornerRadius = 16
        backBtn.addTarget(self, action: #selector(handleBackToKeyboard), for: .touchUpInside)
        contentRoot.addSubview(backBtn)

        let delBtn = makeHoldBackspaceButton(frame: CGRect(x: w - 54, y: footerY + 4, width: 46, height: 32))
        contentRoot.addSubview(delBtn)

        let tabAreaX: CGFloat = 60
        let tabAreaW = max(60, w - 120)
        let tabW = tabAreaW / CGFloat(cats.count)
        let symCfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        for (idx, c) in cats.enumerated() {
            let tBtn = UIButton(type: .system)
            tBtn.tag = idx
            tBtn.frame = CGRect(x: tabAreaX + CGFloat(idx) * tabW, y: footerY + 4, width: tabW, height: 32)
            tBtn.setImage(UIImage(systemName: c.tabIcon, withConfiguration: symCfg), for: .normal)
            tBtn.layer.cornerRadius = 8
            if idx == safeIdx {
                tBtn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
                tBtn.tintColor = ClickTypePalette.keyForeground(dark: isDark)
            } else {
                tBtn.tintColor = ClickTypePalette.mutedForeground(dark: isDark)
            }
            tBtn.addTarget(self, action: #selector(handleEmojiTabTap(_:)), for: .touchUpInside)
            contentRoot.addSubview(tBtn)
            emojiTabButtons.append(tBtn)
        }

        // 8x5 Horizontal Paged Grid (Kaomoji uses 3x5 wider cells on category 0 tail)
        let gridY = headerH + 2
        let gridH = max(80, footerY - gridY - 2)
        let pageScroll = UIScrollView(frame: CGRect(x: 0, y: gridY, width: w, height: gridH))
        pageScroll.isPagingEnabled = true
        pageScroll.showsHorizontalScrollIndicator = false
        contentRoot.addSubview(pageScroll)
        self.emojiPageScroll = pageScroll

        let items = cat.items
        let isMixedFirst = (safeIdx == 0)
        if isMixedFirst {
            // Split recent emojis (8x2) + kaomojis (3x3) across clean pages
            let cols = 4
            let rows = 5
            let perPage = cols * rows
            let pages = max(1, Int(ceil(Double(items.count) / Double(perPage))))
            let cellW = (w - 16) / CGFloat(cols)
            let cellH = gridH / CGFloat(rows)
            for p in 0..<pages {
                let baseX = CGFloat(p) * w + 8
                for slot in 0..<perPage {
                    let i = p * perPage + slot
                    if i >= items.count { break }
                    let r = slot / cols
                    let c = slot % cols
                    let item = items[i]
                    let btn = UIButton(type: .system)
                    btn.frame = CGRect(x: baseX + CGFloat(c) * cellW, y: CGFloat(r) * cellH, width: cellW - 2, height: cellH - 2)
                    btn.setTitle(item, for: .normal)
                    btn.titleLabel?.font = .systemFont(ofSize: item.count > 2 ? 12 : 24)
                    btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
                    btn.addTarget(self, action: #selector(handleEmojiItemTap(_:)), for: .touchUpInside)
                    pageScroll.addSubview(btn)
                }
            }
            pageScroll.contentSize = CGSize(width: CGFloat(pages) * w, height: gridH)
        } else {
            let cols = 8
            let rows = 5
            let perPage = cols * rows
            let pages = max(1, Int(ceil(Double(items.count) / Double(perPage))))
            let cellW = (w - 12) / CGFloat(cols)
            let cellH = gridH / CGFloat(rows)
            for p in 0..<pages {
                let baseX = CGFloat(p) * w + 6
                for slot in 0..<perPage {
                    let i = p * perPage + slot
                    if i >= items.count { break }
                    let r = slot / cols
                    let c = slot % cols
                    let em = items[i]
                    let btn = UIButton(type: .system)
                    btn.frame = CGRect(x: baseX + CGFloat(c) * cellW, y: CGFloat(r) * cellH, width: cellW, height: cellH)
                    btn.setTitle(em, for: .normal)
                    btn.titleLabel?.font = .systemFont(ofSize: 25)
                    btn.addTarget(self, action: #selector(handleEmojiItemTap(_:)), for: .touchUpInside)
                    pageScroll.addSubview(btn)
                }
            }
            pageScroll.contentSize = CGSize(width: CGFloat(pages) * w, height: gridH)
        }
    }

    // MARK: - 2. 2x4 Main Feature Menu (`main_feature_menu`)
    private func buildMainFeatureMenu() {
        let w = bounds.width
        let h = bounds.height

        // Header (38pt): left `∧` collapse, right `切换浅/深色` pill + `键盘选择` circle
        let collapseBtn = UIButton(type: .system)
        collapseBtn.frame = CGRect(x: 10, y: 6, width: 34, height: 28)
        collapseBtn.setImage(UIImage(systemName: "chevron.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        collapseBtn.backgroundColor = ClickTypePalette.toolbarCircleBackground(dark: isDark)
        collapseBtn.tintColor = ClickTypePalette.keyForeground(dark: isDark)
        collapseBtn.layer.cornerRadius = 14
        collapseBtn.addTarget(self, action: #selector(handleBackToKeyboard), for: .touchUpInside)
        contentRoot.addSubview(collapseBtn)

        let themePill = UIButton(type: .system)
        themePill.frame = CGRect(x: w - 140, y: 6, width: 88, height: 28)
        themePill.setTitle(isDark ? "☀ 切换素白" : "☾ 切换墨黑", for: .normal)
        themePill.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
        themePill.backgroundColor = ClickTypePalette.toolbarCircleBackground(dark: isDark)
        themePill.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
        themePill.layer.cornerRadius = 14
        themePill.addTarget(self, action: #selector(handleThemeToggleTap), for: .touchUpInside)
        contentRoot.addSubview(themePill)

        let gearBtn = UIButton(type: .system)
        gearBtn.frame = CGRect(x: w - 44, y: 6, width: 32, height: 28)
        gearBtn.setImage(UIImage(systemName: "slider.horizontal.3", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)), for: .normal)
        gearBtn.backgroundColor = ClickTypePalette.toolbarCircleBackground(dark: isDark)
        gearBtn.tintColor = ClickTypePalette.keyForeground(dark: isDark)
        gearBtn.layer.cornerRadius = 14
        gearBtn.addTarget(self, action: #selector(handleMenuPageToggle), for: .touchUpInside)
        contentRoot.addSubview(gearBtn)

        let gridY: CGFloat = 42
        let gridH = max(120, h - gridY - 22)
        let cols = 4
        let rows = 2
        let padX: CGFloat = 12
        let gapX: CGFloat = 10
        let gapY: CGFloat = 10
        let cardW = (w - padX * 2 - CGFloat(cols - 1) * gapX) / CGFloat(cols)
        let cardH = (gridH - gapY) / CGFloat(rows)

        if menuPageIndex == 0 {
            let items: [(id: Int, label: String, icon: String)] = [
                (1, "语音转文字", "mic.fill"),
                (2, "表情", "face.smiling"),
                (3, "键盘选择", "square.grid.3x3.fill"),
                (4, "定制工具栏", "sparkles"),
                (5, "剪贴板", "doc.on.clipboard"),
                (6, "常用语", "text.bubble"),
                (7, "手写找字", "scribble.variable"),
                (8, "AI录音笔", "waveform")
            ]
            for (idx, item) in items.enumerated() {
                let r = idx / cols
                let c = idx % cols
                let card = makeMenuCard(
                    frame: CGRect(x: padX + CGFloat(c) * (cardW + gapX), y: gridY + CGFloat(r) * (cardH + gapY), width: cardW, height: cardH),
                    title: item.label,
                    systemIcon: item.icon,
                    selected: false,
                    tag: item.id,
                    action: #selector(handleMainMenuItemTap(_:))
                )
                contentRoot.addSubview(card)
            }
        } else {
            let prefs = ClickTypePreferences.shared
            let toggles: [(id: Int, label: String, icon: String, on: Bool)] = [
                (101, "模糊音纠错", "waveform.path.ecg", prefs.fuzzyPinyinEnabled),
                (102, "按键震动", "iphone.radiowaves.left.and.right", prefs.hapticEnabled),
                (103, "光标内嵌拼音", "character.cursor.ibeam", prefs.inlinePreeditEnabled),
                (104, "动态词频学习", "brain.head.profile", prefs.localLearnEnabled),
                (105, "多语种拉丁/日韩", "globe", [.japanese, .korean, .european].contains(prefs.keyboardMode)),
                (106, "小鹤双拼", "keyboard", prefs.keyboardMode == .shuangpin),
                (107, "符号大全", "number", false),
                (108, "返回第一页", "arrow.uturn.backward", false)
            ]
            for (idx, t) in toggles.enumerated() {
                let r = idx / cols
                let c = idx % cols
                let card = makeMenuCard(
                    frame: CGRect(x: padX + CGFloat(c) * (cardW + gapX), y: gridY + CGFloat(r) * (cardH + gapY), width: cardW, height: cardH),
                    title: t.label,
                    systemIcon: t.icon,
                    selected: t.on,
                    tag: t.id,
                    action: #selector(handleMainMenuPage2Tap(_:))
                )
                contentRoot.addSubview(card)
            }
        }

        // Pagination Dots (2 pages)
        let dotY = h - 14
        for p in 0..<2 {
            let dot = UIButton(type: .system)
            dot.tag = p
            dot.frame = CGRect(x: w / 2 - 14 + CGFloat(p) * 16, y: dotY, width: 10, height: 6)
            dot.layer.cornerRadius = 3
            dot.backgroundColor = (p == menuPageIndex)
                ? ClickTypePalette.keyForeground(dark: isDark)
                : ClickTypePalette.mutedForeground(dark: isDark).withAlphaComponent(0.35)
            dot.addTarget(self, action: #selector(handleDotTap(_:)), for: .touchUpInside)
            contentRoot.addSubview(dot)
        }
    }

    // MARK: - 3. Keyboard Selector Submenu (`keyboard_selector_submenu`)
    private func buildKeyboardSelectorSubmenu() {
        let w = bounds.width
        let h = bounds.height
        buildSubmenuHeader(title: "键盘选择", backAction: #selector(handleBackToMainMenu))

        let currentMode = ClickTypePreferences.shared.keyboardMode
        let options: [(mode: ClickTypeKeyboardMode?, label: String, badge: String)] = [
            (.t9Pinyin, "九宫格拼音", "九"),
            (.qwerty26, "全键盘拼音", "26"),
            (.handwriting, "手写键盘", "写"),
            (.stroke, "笔画键盘", "ㄥ"),
            (.wubi, "五笔键盘", "五"),
            (.shuangpin, "双拼键盘", "双"),
            (nil, "日/韩/法西德", "🌐"),
            (.qwerty26, "键盘管理", "⚙")
        ]

        let gridY: CGFloat = 42
        let gridH = max(120, h - gridY - 12)
        let cols = 4
        let rows = 2
        let padX: CGFloat = 12
        let gap: CGFloat = 10
        let cardW = (w - padX * 2 - CGFloat(cols - 1) * gap) / CGFloat(cols)
        let cardH = (gridH - gap) / CGFloat(rows)

        for (idx, opt) in options.enumerated() {
            let r = idx / cols
            let c = idx % cols
            let isMultiActive = (opt.mode == nil && [.japanese, .korean, .european].contains(currentMode))
            let isSelected = (idx < 6 && opt.mode == currentMode) || isMultiActive
            let card = makeBadgeCard(
                frame: CGRect(x: padX + CGFloat(c) * (cardW + gap), y: gridY + CGFloat(r) * (cardH + gap), width: cardW, height: cardH),
                badge: opt.badge,
                title: opt.label,
                selected: isSelected,
                tag: idx,
                action: #selector(handleKeyboardOptionTap(_:))
            )
            contentRoot.addSubview(card)
        }
    }

    private func buildMultilingualSubmenu() {
        let w = bounds.width
        let h = bounds.height
        buildSubmenuHeader(title: "多语种键盘切换", backAction: #selector(handleOpenKeyboardSelector))

        let current = ClickTypePreferences.shared.keyboardMode
        let langs: [(mode: ClickTypeKeyboardMode, label: String, badge: String)] = [
            (.qwerty26, "中文 / English", "CN/EN"),
            (.japanese, "日本語 (かな)", "あ"),
            (.korean, "한국어 (두벌식)", "한글"),
            (.european, "Français / ES / DE", "ÀÜÑ")
        ]
        let gridY: CGFloat = 48
        let gridH = max(110, h - gridY - 18)
        let cols = 2
        let rows = 2
        let padX: CGFloat = 14
        let gap: CGFloat = 10
        let cardW = (w - padX * 2 - gap) / 2
        let cardH = (gridH - gap) / CGFloat(rows)

        for (idx, item) in langs.enumerated() {
            let r = idx / cols
            let c = idx % cols
            let card = makeBadgeCard(
                frame: CGRect(x: padX + CGFloat(c) * (cardW + gap), y: gridY + CGFloat(r) * (cardH + gap), width: cardW, height: cardH),
                badge: item.badge,
                title: item.label,
                selected: current == item.mode,
                tag: idx,
                action: #selector(handleMultilingualTap(_:))
            )
            contentRoot.addSubview(card)
        }
    }

    // MARK: - 4. Categorized Symbols Panel (`符号`)
    private func buildSymbolsPanel() {
        let w = bounds.width
        let h = bounds.height
        let categories: [(name: String, list: [String])] = [
            ("常用", ["，","。","？","！","、","：","；","“","”","‘","’","（","）","【","】","《","》","…","—","～","·","@","#","¥","$","%","&","*","+","-","/","="]),
            ("英文", [",",".","?","!",":",";","\"","'","(",")","[","]","{","}","<",">","/","\\","|","~","`","@","#","$","%","^","&","*","_","-","+","="]),
            ("数学", ["+","-","×","÷","=","≠","≈","±","<",">","≤","≥","∞","√","∑","∏","∫","π","°","%","‰","∠","⊥","∥","∈","∉","∩","∪","⊂","⊃","∴","∵"]),
            ("序号", ["①","②","③","④","⑤","⑥","⑦","⑧","⑨","⑩","1.","2.","3.","4.","5.","Ⅰ","Ⅱ","Ⅲ","Ⅳ","Ⅴ","★","☆","●","○","◆","◇","■","□","▲","△","✓","✗"]),
            ("颜文字", ClickTypeEmojiCatalog.kaomojis)
        ]
        let safeCat = max(0, min(categories.count - 1, symbolCategoryIndex))

        let railW: CGFloat = 62
        let footerH: CGFloat = 40
        let bodyH = h - footerH

        // Left category rail
        for (idx, cat) in categories.enumerated() {
            let itemH = bodyH / CGFloat(categories.count)
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.frame = CGRect(x: 6, y: 4 + CGFloat(idx) * itemH, width: railW - 8, height: itemH - 4)
            btn.setTitle(cat.name, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: idx == safeCat ? .semibold : .regular)
            btn.layer.cornerRadius = 7
            if idx == safeCat {
                btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
                btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            } else {
                btn.setTitleColor(ClickTypePalette.mutedForeground(dark: isDark), for: .normal)
            }
            btn.addTarget(self, action: #selector(handleSymbolCatTap(_:)), for: .touchUpInside)
            contentRoot.addSubview(btn)
        }

        // Scrollable symbol grid
        let scroll = UIScrollView(frame: CGRect(x: railW + 4, y: 4, width: w - railW - 10, height: bodyH - 6))
        contentRoot.addSubview(scroll)

        let syms = categories[safeCat].list
        let cols = (safeCat == 4) ? 2 : 5
        let gap: CGFloat = 6
        let cellW = (scroll.bounds.width - CGFloat(cols - 1) * gap) / CGFloat(cols)
        let cellH: CGFloat = 38
        for (i, s) in syms.enumerated() {
            let r = i / cols
            let c = i % cols
            let btn = UIButton(type: .system)
            btn.frame = CGRect(x: CGFloat(c) * (cellW + gap), y: CGFloat(r) * (cellH + gap), width: cellW, height: cellH)
            btn.setTitle(s, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: safeCat == 4 ? 13 : 16, weight: .regular)
            btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
            btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            btn.layer.cornerRadius = 7
            btn.addTarget(self, action: #selector(handleEmojiItemTap(_:)), for: .touchUpInside)
            scroll.addSubview(btn)
        }
        let rows = Int(ceil(Double(syms.count) / Double(cols)))
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: CGFloat(rows) * (cellH + gap))

        // Footer
        let footerY = h - footerH
        let backBtn = UIButton(type: .system)
        backBtn.frame = CGRect(x: 8, y: footerY + 4, width: 52, height: 32)
        if let kbImg = UIImage(systemName: "keyboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)) {
            backBtn.setImage(kbImg, for: .normal)
        } else {
            backBtn.setTitle("ABC", for: .normal)
        }
        backBtn.tintColor = ClickTypePalette.returnKeyForeground(dark: isDark)
        backBtn.backgroundColor = ClickTypePalette.returnKeyBackground(dark: isDark)
        backBtn.setTitleColor(ClickTypePalette.returnKeyForeground(dark: isDark), for: .normal)
        backBtn.layer.cornerRadius = 16
        backBtn.addTarget(self, action: #selector(handleBackToKeyboard), for: .touchUpInside)
        contentRoot.addSubview(backBtn)

        let delBtn = makeHoldBackspaceButton(frame: CGRect(x: w - 60, y: footerY + 4, width: 52, height: 32))
        contentRoot.addSubview(delBtn)
    }

    // MARK: - 5. Clipboard & Frequent Phrases Panel (`剪贴板` / `常用语`)
    private func buildClipboardOrPhrasesPanel(isClipboard: Bool) {
        let w = bounds.width
        let h = bounds.height
        let prefs = ClickTypePreferences.shared

        if isClipboard, allowPasteboardRead, UIPasteboard.general.hasStrings,
           let pb = UIPasteboard.general.string, !pb.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            prefs.recordClipboardItem(pb)
        }

        // Header tabs
        let backBtn = UIButton(type: .system)
        backBtn.frame = CGRect(x: 8, y: 6, width: 34, height: 28)
        backBtn.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        backBtn.tintColor = ClickTypePalette.keyForeground(dark: isDark)
        backBtn.addTarget(self, action: #selector(handleBackToKeyboard), for: .touchUpInside)
        contentRoot.addSubview(backBtn)

        let seg = UISegmentedControl(items: ["剪贴板", "常用语"])
        seg.selectedSegmentIndex = isClipboard ? 0 : 1
        seg.frame = CGRect(x: 48, y: 6, width: 150, height: 28)
        seg.addTarget(self, action: #selector(handleClipPhraseSegChanged(_:)), for: .valueChanged)
        contentRoot.addSubview(seg)

        let actionBtn = UIButton(type: .system)
        actionBtn.frame = CGRect(x: w - 92, y: 6, width: 82, height: 28)
        actionBtn.setTitle(isClipboard ? "清空记录" : "+存剪贴板", for: .normal)
        actionBtn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
        actionBtn.backgroundColor = ClickTypePalette.toolbarCircleBackground(dark: isDark)
        actionBtn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
        actionBtn.layer.cornerRadius = 8
        actionBtn.addTarget(self, action: isClipboard ? #selector(handleClearClipboardHistory) : #selector(handleSavePasteboardAsPhrase), for: .touchUpInside)
        contentRoot.addSubview(actionBtn)

        let items = isClipboard ? prefs.clipboardHistory : prefs.frequentPhrases
        let scroll = UIScrollView(frame: CGRect(x: 10, y: 40, width: w - 20, height: h - 46))
        contentRoot.addSubview(scroll)

        if items.isEmpty {
            let empty = UILabel(frame: CGRect(x: 12, y: 40, width: scroll.bounds.width - 24, height: 60))
            empty.numberOfLines = 2
            empty.textAlignment = .center
            empty.font = .systemFont(ofSize: 12.5)
            empty.textColor = ClickTypePalette.mutedForeground(dark: isDark)
            empty.text = isClipboard
                ? "本地剪贴板暂无记录\n（复制文本后唤起面板即可一键粘贴，0 字节联网）"
                : "暂无常用语，可复制一句话后点右上角「+存剪贴板」添加"
            scroll.addSubview(empty)
        } else {
            var y: CGFloat = 2
            for (idx, text) in items.enumerated() {
                let row = UIView(frame: CGRect(x: 0, y: y, width: scroll.bounds.width, height: 38))
                row.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
                row.layer.cornerRadius = 8

                let insertBtn = UIButton(type: .system)
                insertBtn.frame = CGRect(x: 10, y: 0, width: row.bounds.width - 44, height: 38)
                insertBtn.contentHorizontalAlignment = .left
                insertBtn.setTitle(text.replacingOccurrences(of: "\n", with: " "), for: .normal)
                insertBtn.accessibilityValue = text
                insertBtn.titleLabel?.font = .systemFont(ofSize: 13.5)
                insertBtn.titleLabel?.lineBreakMode = .byTruncatingTail
                insertBtn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
                insertBtn.addTarget(self, action: #selector(handleInsertAccessibilityValue(_:)), for: .touchUpInside)
                row.addSubview(insertBtn)

                let del = UIButton(type: .system)
                del.tag = idx
                del.frame = CGRect(x: row.bounds.width - 34, y: 5, width: 28, height: 28)
                del.setImage(UIImage(systemName: "trash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12)), for: .normal)
                del.tintColor = ClickTypePalette.mutedForeground(dark: isDark)
                del.addTarget(self, action: isClipboard ? #selector(handleDeleteClipItem(_:)) : #selector(handleDeletePhraseItem(_:)), for: .touchUpInside)
                row.addSubview(del)

                scroll.addSubview(row)
                y += 43
            }
            scroll.contentSize = CGSize(width: scroll.bounds.width, height: y + 4)
        }
    }

    // MARK: - 6. Dedicated Voice-to-Text & AI Voice Recorder Panel (`语音转文字` / `AI录音笔`)
    private func buildVoiceRecorderPanel(memoMode: Bool) {
        let w = bounds.width
        let h = bounds.height

        buildSubmenuHeader(
            title: memoMode ? "AI录音笔 · 端侧实时速记" : "语音转文字 · 免跳转离线听写",
            backAction: #selector(handleBackToKeyboard)
        )

        // Language locale selector pills
        let locales: [(id: String, name: String)] = [
            ("zh-CN", "普通话"),
            ("en-US", "English"),
            ("ja-JP", "日本語"),
            ("ko-KR", "한국어")
        ]
        let pillW: CGFloat = 64
        let startX = w - CGFloat(locales.count) * (pillW + 4) - 8
        for (i, loc) in locales.enumerated() {
            let pBtn = UIButton(type: .system)
            pBtn.tag = i
            pBtn.frame = CGRect(x: max(120, startX) + CGFloat(i) * (pillW + 4), y: 7, width: pillW, height: 24)
            pBtn.setTitle(loc.name, for: .normal)
            pBtn.titleLabel?.font = .systemFont(ofSize: 11, weight: .medium)
            pBtn.layer.cornerRadius = 12
            let active = (voiceLocaleID == loc.id)
            pBtn.backgroundColor = active ? ClickTypePalette.returnKeyBackground(dark: isDark) : ClickTypePalette.toolbarCircleBackground(dark: isDark)
            pBtn.setTitleColor(active ? ClickTypePalette.returnKeyForeground(dark: isDark) : ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            pBtn.addTarget(self, action: #selector(handleVoiceLocalePillTap(_:)), for: .touchUpInside)
            if pBtn.frame.maxX <= w - 6 {
                contentRoot.addSubview(pBtn)
            }
        }

        // Waveform Card
        let card = UIView(frame: CGRect(x: 12, y: 42, width: w - 24, height: h - 102))
        card.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
        card.layer.cornerRadius = 12
        contentRoot.addSubview(card)

        let stLbl = UILabel(frame: CGRect(x: 12, y: 8, width: card.bounds.width - 24, height: 18))
        stLbl.font = .systemFont(ofSize: 11.5, weight: .medium)
        stLbl.textAlignment = .center
        stLbl.textColor = ClickTypePalette.mutedForeground(dark: isDark)
        stLbl.text = voiceStatusText
        card.addSubview(stLbl)
        self.liveVoiceStatusLabel = stLbl

        let barCount = 12
        let totalBarsW = CGFloat(barCount) * 4 + CGFloat(barCount - 1) * 5
        let barStartX = (card.bounds.width - totalBarsW) / 2
        for i in 0..<barCount {
            let bar = UIView(frame: CGRect(x: barStartX + CGFloat(i) * 9, y: 38, width: 4, height: 6))
            bar.backgroundColor = ClickTypePalette.keyForeground(dark: isDark)
            bar.layer.cornerRadius = 2
            card.addSubview(bar)
            liveWaveBars.append(bar)
        }

        let trLbl = UILabel(frame: CGRect(x: 14, y: 56, width: card.bounds.width - 28, height: max(28, card.bounds.height - 62)))
        trLbl.font = .systemFont(ofSize: 13.5, weight: .regular)
        trLbl.numberOfLines = 3
        trLbl.textAlignment = .center
        trLbl.textColor = ClickTypePalette.keyForeground(dark: isDark)
        let latestMemo = ClickTypePreferences.shared.voiceMemos.first
        trLbl.text = !voiceLiveTranscript.isEmpty
            ? voiceLiveTranscript
            : (memoMode && latestMemo != nil ? "最近速记：\(latestMemo!)" : "说话内容将通过本机语音识别实时写入光标，并自动添加标点")
        card.addSubview(trLbl)
        self.liveVoiceTranscriptLabel = trLbl

        // Bottom Controls: Start/Stop Button + Backspace
        let mainBtn = UIButton(type: .system)
        mainBtn.frame = CGRect(x: 12, y: h - 50, width: w - 80, height: 40)
        mainBtn.setTitle(isVoiceListening ? "停止录音" : "开始说话", for: .normal)
        mainBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        mainBtn.backgroundColor = ClickTypePalette.returnKeyBackground(dark: isDark)
        mainBtn.setTitleColor(ClickTypePalette.returnKeyForeground(dark: isDark), for: .normal)
        mainBtn.layer.cornerRadius = 10
        mainBtn.addTarget(self, action: #selector(handleToggleVoiceTap), for: .touchUpInside)
        contentRoot.addSubview(mainBtn)
        self.liveVoiceActionButton = mainBtn

        let delBtn = makeHoldBackspaceButton(frame: CGRect(x: w - 60, y: h - 50, width: 48, height: 40))
        contentRoot.addSubview(delBtn)
    }

    // MARK: - 7. Toolbar Customizer (`定制工具栏`)
    private func buildToolbarCustomizerPanel() {
        let w = bounds.width
        let h = bounds.height
        buildSubmenuHeader(title: "定制顶部工具栏快捷项", backAction: #selector(handleBackToMainMenu))

        let allItems: [(key: String, title: String)] = [
            ("ai_ask", "AI+ 智能问答与润色"),
            ("live_translate", "A⇄ 边写边译"),
            ("clipboard", "本地剪贴板"),
            ("emoji", "表情与颜文字"),
            ("voice", "顶部快捷麦克风"),
            ("collapse", "收起键盘按钮")
        ]
        let active = Set(ClickTypePreferences.shared.toolbarActions)
        let cols = 2
        let padX: CGFloat = 12
        let gap: CGFloat = 8
        let cardW = (w - padX * 2 - gap) / 2
        let cardH: CGFloat = max(44, (h - 56 - gap * 2) / 3)

        for (idx, item) in allItems.enumerated() {
            let r = idx / cols
            let c = idx % cols
            let isOn = active.contains(item.key)
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.frame = CGRect(x: padX + CGFloat(c) * (cardW + gap), y: 44 + CGFloat(r) * (cardH + gap), width: cardW, height: cardH)
            btn.setTitle((isOn ? "✓ " : "○ ") + item.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: isOn ? .semibold : .regular)
            btn.backgroundColor = isOn ? ClickTypePalette.returnKeyBackground(dark: isDark) : ClickTypePalette.letterKeyBackground(dark: isDark)
            btn.setTitleColor(isOn ? ClickTypePalette.returnKeyForeground(dark: isDark) : ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            btn.layer.cornerRadius = 10
            btn.addTarget(self, action: #selector(handleToolbarToggleItem(_:)), for: .touchUpInside)
            contentRoot.addSubview(btn)
        }
    }

    // MARK: - Helpers
    private func buildSubmenuHeader(title: String, backAction: Selector) {
        let backBtn = UIButton(type: .system)
        backBtn.frame = CGRect(x: 8, y: 6, width: 34, height: 28)
        backBtn.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        backBtn.tintColor = ClickTypePalette.keyForeground(dark: isDark)
        backBtn.addTarget(self, action: backAction, for: .touchUpInside)
        contentRoot.addSubview(backBtn)

        let lbl = UILabel(frame: CGRect(x: 44, y: 6, width: 200, height: 28))
        lbl.text = title
        lbl.font = .systemFont(ofSize: 13.5, weight: .semibold)
        lbl.textColor = ClickTypePalette.keyForeground(dark: isDark)
        contentRoot.addSubview(lbl)
    }

    private func makeMenuCard(frame: CGRect, title: String, systemIcon: String, selected: Bool, tag: Int, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.tag = tag
        btn.frame = frame
        btn.backgroundColor = selected ? ClickTypePalette.returnKeyBackground(dark: isDark) : ClickTypePalette.letterKeyBackground(dark: isDark)
        btn.layer.cornerRadius = 12
        let fg = selected ? ClickTypePalette.returnKeyForeground(dark: isDark) : ClickTypePalette.keyForeground(dark: isDark)

        let iconView = UIImageView(image: UIImage(systemName: systemIcon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
        iconView.tintColor = fg
        iconView.contentMode = .scaleAspectFit
        iconView.frame = CGRect(x: (frame.width - 26) / 2, y: max(10, frame.height * 0.20), width: 26, height: 26)
        iconView.isUserInteractionEnabled = false
        btn.addSubview(iconView)

        let lbl = UILabel(frame: CGRect(x: 4, y: frame.height - 26, width: frame.width - 8, height: 18))
        lbl.text = title
        lbl.textAlignment = .center
        lbl.font = .systemFont(ofSize: 11.5, weight: .medium)
        lbl.textColor = fg
        lbl.isUserInteractionEnabled = false
        btn.addSubview(lbl)

        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeBadgeCard(frame: CGRect, badge: String, title: String, selected: Bool, tag: Int, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.tag = tag
        btn.frame = frame
        btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
        btn.layer.cornerRadius = 12
        if selected {
            btn.layer.borderWidth = 2.0
            btn.layer.borderColor = ClickTypePalette.returnKeyBackground(dark: isDark).cgColor
        }

        let badgeLbl = UILabel(frame: CGRect(x: 4, y: max(8, frame.height * 0.16), width: frame.width - 8, height: 28))
        badgeLbl.text = badge
        badgeLbl.textAlignment = .center
        badgeLbl.font = .systemFont(ofSize: 18, weight: .bold)
        badgeLbl.textColor = ClickTypePalette.keyForeground(dark: isDark)
        badgeLbl.isUserInteractionEnabled = false
        btn.addSubview(badgeLbl)

        let lbl = UILabel(frame: CGRect(x: 4, y: frame.height - 26, width: frame.width - 8, height: 18))
        lbl.text = selected ? "✓ \(title)" : title
        lbl.textAlignment = .center
        lbl.font = .systemFont(ofSize: 11, weight: selected ? .semibold : .medium)
        lbl.textColor = selected ? ClickTypePalette.keyForeground(dark: isDark) : ClickTypePalette.mutedForeground(dark: isDark)
        lbl.isUserInteractionEnabled = false
        btn.addSubview(lbl)

        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeHoldBackspaceButton(frame: CGRect) -> UIButton {
        let btn = UIButton(type: .system)
        btn.frame = frame
        if let delImg = UIImage(systemName: "delete.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)) {
            btn.setImage(delImg, for: .normal)
        } else {
            btn.setTitle("⌫", for: .normal)
        }
        btn.tintColor = ClickTypePalette.keyForeground(dark: isDark)
        btn.backgroundColor = ClickTypePalette.funcKeyBackground(dark: isDark)
        btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
        btn.layer.cornerRadius = min(16, frame.height / 2)
        btn.addTarget(self, action: #selector(handleBackspaceDown), for: .touchDown)
        btn.addTarget(self, action: #selector(handleBackspaceUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return btn
    }

    // MARK: - Actions
    @objc private func handleBackToKeyboard() {
        ClickTypeHaptics.shared.functionTap()
        showPanel(.none)
        onCloseToKeyboard?()
    }

    @objc private func handleBackToMainMenu() {
        ClickTypeHaptics.shared.functionTap()
        showPanel(.mainMenu)
    }

    @objc private func handleOpenKeyboardSelector() {
        ClickTypeHaptics.shared.functionTap()
        showPanel(.keyboardSelector)
    }

    @objc private func handleSwitchToKaomojiCat() {
        ClickTypeHaptics.shared.selectionTick()
        emojiCategoryIndex = 0
        rebuildPanelUI()
    }

    @objc private func handleEmojiTabTap(_ sender: UIButton) {
        ClickTypeHaptics.shared.selectionTick()
        emojiCategoryIndex = sender.tag
        rebuildPanelUI()
    }

    @objc private func handleEmojiItemTap(_ sender: UIButton) {
        guard let txt = sender.title(for: .normal), !txt.isEmpty else { return }
        ClickTypeHaptics.shared.keyTap()
        if txt.unicodeScalars.first?.properties.isEmojiPresentation == true || txt.count <= 2 {
            ClickTypePreferences.shared.recordEmojiUse(txt)
        }
        onInsertText?(txt)
    }

    @objc private func handleThemeToggleTap() {
        let next = isDark ? "light" : "dark"
        ClickTypePreferences.shared.themeMode = next
        onThemeToggled?()
    }

    @objc private func handleMenuPageToggle() {
        menuPageIndex = (menuPageIndex + 1) % 2
        rebuildPanelUI()
    }

    @objc private func handleDotTap(_ sender: UIButton) {
        menuPageIndex = sender.tag
        rebuildPanelUI()
    }

    @objc private func handleMainMenuItemTap(_ sender: UIButton) {
        switch sender.tag {
        case 1:
            showPanel(.voiceRecorder(memoMode: false))
            if !isVoiceListening { onToggleVoiceRecording?() }
        case 2:
            showPanel(.emoji)
        case 3:
            showPanel(.keyboardSelector)
        case 4:
            showPanel(.toolbarCustomizer)
        case 5:
            showPanel(.clipboard)
        case 6:
            showPanel(.frequentPhrases)
        case 7:
            showPanel(.none)
            onSelectKeyboardMode?(.handwriting, true)
        case 8:
            showPanel(.voiceRecorder(memoMode: true))
            if !isVoiceListening { onToggleVoiceRecording?() }
        default:
            break
        }
    }

    @objc private func handleMainMenuPage2Tap(_ sender: UIButton) {
        let prefs = ClickTypePreferences.shared
        switch sender.tag {
        case 101:
            prefs.fuzzyPinyinEnabled.toggle()
            onEnginePrefsChanged?()
            rebuildPanelUI()
        case 102:
            prefs.hapticEnabled.toggle()
            rebuildPanelUI()
        case 103:
            prefs.inlinePreeditEnabled.toggle()
            rebuildPanelUI()
        case 104:
            prefs.localLearnEnabled.toggle()
            onEnginePrefsChanged?()
            rebuildPanelUI()
        case 105:
            showPanel(.multilingualSelector)
        case 106:
            let target: ClickTypeKeyboardMode = (prefs.keyboardMode == .shuangpin) ? .qwerty26 : .shuangpin
            showPanel(.none)
            onSelectKeyboardMode?(target, false)
        case 107:
            showPanel(.symbols)
        case 108:
            menuPageIndex = 0
            rebuildPanelUI()
        default:
            break
        }
    }

    @objc private func handleKeyboardOptionTap(_ sender: UIButton) {
        switch sender.tag {
        case 0:
            showPanel(.none); onSelectKeyboardMode?(.t9Pinyin, false)
        case 1:
            showPanel(.none); onSelectKeyboardMode?(.qwerty26, false)
        case 2:
            showPanel(.none); onSelectKeyboardMode?(.handwriting, false)
        case 3:
            showPanel(.none); onSelectKeyboardMode?(.stroke, false)
        case 4:
            showPanel(.none); onSelectKeyboardMode?(.wubi, false)
        case 5:
            showPanel(.none); onSelectKeyboardMode?(.shuangpin, false)
        case 6, 7:
            showPanel(.multilingualSelector)
        default:
            break
        }
    }

    @objc private func handleMultilingualTap(_ sender: UIButton) {
        let modes: [ClickTypeKeyboardMode] = [.qwerty26, .japanese, .korean, .european]
        guard sender.tag >= 0 && sender.tag < modes.count else { return }
        showPanel(.none)
        onSelectKeyboardMode?(modes[sender.tag], false)
    }

    @objc private func handleSymbolCatTap(_ sender: UIButton) {
        symbolCategoryIndex = sender.tag
        rebuildPanelUI()
    }

    @objc private func handleClipPhraseSegChanged(_ sender: UISegmentedControl) {
        showPanel(sender.selectedSegmentIndex == 0 ? .clipboard : .frequentPhrases)
    }

    @objc private func handleClearClipboardHistory() {
        ClickTypePreferences.shared.clipboardHistory = []
        rebuildPanelUI()
    }

    @objc private func handleSavePasteboardAsPhrase() {
        let sysClip: String? = (allowPasteboardRead && UIPasteboard.general.hasStrings) ? UIPasteboard.general.string : nil
        let pb = sysClip?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ClickTypePreferences.shared.clipboardHistory.first
        if let txt = pb, !txt.isEmpty {
            var list = ClickTypePreferences.shared.frequentPhrases.filter { $0 != txt }
            list.insert(txt, at: 0)
            ClickTypePreferences.shared.frequentPhrases = list
            rebuildPanelUI()
        }
    }

    @objc private func handleInsertAccessibilityValue(_ sender: UIButton) {
        if let val = sender.accessibilityValue, !val.isEmpty {
            onInsertText?(val)
        }
    }

    @objc private func handleDeleteClipItem(_ sender: UIButton) {
        var list = ClickTypePreferences.shared.clipboardHistory
        if sender.tag >= 0 && sender.tag < list.count {
            list.remove(at: sender.tag)
            ClickTypePreferences.shared.clipboardHistory = list
            rebuildPanelUI()
        }
    }

    @objc private func handleDeletePhraseItem(_ sender: UIButton) {
        var list = ClickTypePreferences.shared.frequentPhrases
        if sender.tag >= 0 && sender.tag < list.count {
            list.remove(at: sender.tag)
            ClickTypePreferences.shared.frequentPhrases = list
            rebuildPanelUI()
        }
    }

    @objc private func handleVoiceLocalePillTap(_ sender: UIButton) {
        let ids = ["zh-CN", "en-US", "ja-JP", "ko-KR"]
        guard sender.tag >= 0 && sender.tag < ids.count else { return }
        voiceLocaleID = ids[sender.tag]
        onSetVoiceLocale?(voiceLocaleID)
        rebuildPanelUI()
    }

    @objc private func handleToggleVoiceTap() {
        onToggleVoiceRecording?()
    }

    @objc private func handleToolbarToggleItem(_ sender: UIButton) {
        let keys = ["ai_ask", "live_translate", "clipboard", "emoji", "voice", "collapse"]
        guard sender.tag >= 0 && sender.tag < keys.count else { return }
        let key = keys[sender.tag]
        var cur = ClickTypePreferences.shared.toolbarActions
        if let idx = cur.firstIndex(of: key) {
            if cur.count > 1 {
                cur.remove(at: idx)
            }
        } else {
            cur.append(key)
        }
        // Keep canonical display order
        let ordered = keys.filter { cur.contains($0) }
        ClickTypePreferences.shared.toolbarActions = ordered
        onToolbarConfigChanged?()
        rebuildPanelUI()
    }

    @objc private func handleBackspaceDown() {
        ClickTypeHaptics.shared.functionTap()
        onBackspace?()
        stopBackspaceRepeat()
        repeatDelayTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.startBackspaceFastTick()
            }
        }
    }

    private func startBackspaceFastTick() {
        repeatTickTimer = Timer.scheduledTimer(withTimeInterval: 0.055, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                ClickTypeHaptics.shared.repeatDeleteTick()
                self?.onBackspace?()
            }
        }
    }

    @objc private func handleBackspaceUp() {
        stopBackspaceRepeat()
    }

    private func stopBackspaceRepeat() {
        repeatDelayTimer?.invalidate()
        repeatDelayTimer = nil
        repeatTickTimer?.invalidate()
        repeatTickTimer = nil
    }
}

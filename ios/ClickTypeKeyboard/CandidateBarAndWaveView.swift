import UIKit

/// 边写边译顶部悬浮层（挂载于 `top_dynamic_bar` 上方，预编辑仅渲染在翻译框内，不污染宿主正文）
@MainActor
public final class LiveTranslationOverlayView: UIView {
    public var onCycleLanguagePair: (() -> Void)?
    public var onClearSource: (() -> Void)?
    public var onClose: (() -> Void)?

    private let pairButton = UIButton(type: .system)
    private let statusHintLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let inputBox = UIView()
    private let contentLabel = UILabel()
    private let clearBtn = UIButton(type: .system)
    private let bottomDivider = CALayer()

    private var isDark: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        pairButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        pairButton.addTarget(self, action: #selector(handlePairTap), for: .touchUpInside)
        addSubview(pairButton)

        statusHintLabel.font = .systemFont(ofSize: 10, weight: .regular)
        statusHintLabel.text = "边写边译 · 退格联动撤回"
        addSubview(statusHintLabel)

        closeButton.setTitle("收起", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        closeButton.addTarget(self, action: #selector(handleCloseTap), for: .touchUpInside)
        addSubview(closeButton)

        inputBox.layer.cornerRadius = 8
        addSubview(inputBox)

        contentLabel.font = .systemFont(ofSize: 14, weight: .regular)
        contentLabel.lineBreakMode = .byTruncatingHead
        inputBox.addSubview(contentLabel)

        clearBtn.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        clearBtn.addTarget(self, action: #selector(handleClearTap), for: .touchUpInside)
        clearBtn.isHidden = true
        inputBox.addSubview(clearBtn)

        layer.addSublayer(bottomDivider)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        pairButton.frame = CGRect(x: 10, y: 2, width: 90, height: 20)
        pairButton.contentHorizontalAlignment = .left
        closeButton.frame = CGRect(x: w - 54, y: 2, width: 44, height: 20)
        closeButton.contentHorizontalAlignment = .right
        statusHintLabel.frame = CGRect(x: 104, y: 2, width: max(0, w - 164), height: 20)

        let boxY: CGFloat = 23
        let boxH = max(24, h - boxY - 4)
        inputBox.frame = CGRect(x: 8, y: boxY, width: max(0, w - 16), height: boxH)
        clearBtn.frame = CGRect(x: inputBox.bounds.width - 28, y: (boxH - 22) / 2, width: 22, height: 22)
        let rightPad: CGFloat = clearBtn.isHidden ? 10 : 32
        contentLabel.frame = CGRect(x: 10, y: 0, width: max(0, inputBox.bounds.width - 10 - rightPad), height: boxH)
        bottomDivider.frame = CGRect(x: 0, y: h - 0.5, width: w, height: 0.5)
    }

    public func applyTheme(dark: Bool) {
        self.isDark = dark
        backgroundColor = ClickTypePalette.keyboardBackground(dark: dark)
        pairButton.setTitleColor(ClickTypePalette.keyForeground(dark: dark), for: .normal)
        statusHintLabel.textColor = ClickTypePalette.mutedForeground(dark: dark)
        closeButton.setTitleColor(ClickTypePalette.mutedForeground(dark: dark), for: .normal)
        inputBox.backgroundColor = ClickTypePalette.letterKeyBackground(dark: dark)
        clearBtn.tintColor = ClickTypePalette.mutedForeground(dark: dark)
        bottomDivider.backgroundColor = ClickTypePalette.divider(dark: dark).cgColor
    }

    public func updateContent(pairLabel: String, sourceText: String, preedit: String) {
        pairButton.setTitle(pairLabel, for: .normal)
        let hasAny = !sourceText.isEmpty || !preedit.isEmpty
        clearBtn.isHidden = !hasAny

        if !hasAny {
            contentLabel.attributedText = NSAttributedString(
                string: "输入要翻译的内容",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 13.5, weight: .regular),
                    .foregroundColor: ClickTypePalette.mutedForeground(dark: isDark)
                ]
            )
        } else {
            let attr = NSMutableAttributedString()
            if !sourceText.isEmpty {
                attr.append(NSAttributedString(
                    string: sourceText,
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 14, weight: .regular),
                        .foregroundColor: ClickTypePalette.keyForeground(dark: isDark)
                    ]
                ))
            }
            if !preedit.isEmpty {
                if !sourceText.isEmpty {
                    attr.append(NSAttributedString(string: " "))
                }
                attr.append(NSAttributedString(
                    string: preedit,
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 13.5, weight: .medium),
                        .foregroundColor: ClickTypePalette.keyForeground(dark: isDark),
                        .underlineStyle: NSUnderlineStyle.single.rawValue,
                        .underlineColor: ClickTypePalette.keyForeground(dark: isDark)
                    ]
                ))
            }
            attr.append(NSAttributedString(
                string: "▏",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: ClickTypePalette.keyForeground(dark: isDark)
                ]
            ))
            contentLabel.attributedText = attr
        }
        setNeedsLayout()
    }

    @objc private func handlePairTap() { onCycleLanguagePair?() }
    @objc private func handleClearTap() { onClearSource?() }
    @objc private func handleCloseTap() { onClose?() }
}

/// 顶部四态复用动态栏：`idle_toolbar` / `composing_candidates` / `post_commit_associations` / `ai_prompt_banner` + 语音律动条
@MainActor
public final class CandidateBarAndWaveView: UIView {

    public enum BarMode: Equatable {
        case idleToolbar
        case composingCandidates
        case postCommitAssociations
        case aiPromptBanner
    }

    public enum ToolbarAction {
        case mainMenu
        case aiAsk
        case liveTranslate
        case clipboard
        case emoji
        case voice
        case collapseKeyboard
    }

    public var onToolbarAction: ((ToolbarAction) -> Void)?
    public var onSelectCandidate: ((Int, ClickTypeCandidate) -> Void)?
    public var onSelectAssociation: ((String) -> Void)?
    public var onTapSemanticAICapsule: ((String) -> Void)?
    public var onSelectAIResponse: ((String) -> Void)?
    public var onDismissBannerOrAssociations: (() -> Void)?
    public var onTapVoiceButton: (() -> Void)?
    public var onToggleDrawer: ((Bool) -> Void)?

    public private(set) var barMode: BarMode = .idleToolbar
    public private(set) var isDrawerExpanded: Bool = false
    public var isLiveTranslateActive: Bool = false {
        didSet { updateToolbarHighlights() }
    }
    public var isMainMenuOpen: Bool = false {
        didSet { updateToolbarHighlights() }
    }

    // 1. Idle Toolbar Views
    private let idleContainer = UIView()
    private let menuCircleBtn = UIButton(type: .system)
    private let toolbarStack = UIStackView()
    private var translateBtnRef: UIButton?

    // 2. Composing Candidates Views
    private let composingContainer = UIView()
    private let candScroll = UIScrollView()
    private let candStack = UIStackView()
    private let expandButton = UIButton(type: .system)
    private var currentCandidates: [ClickTypeCandidate] = []

    // 3. Post-Commit Associations & Semantic AI+ Capsule Views
    private let assocContainer = UIView()
    private let aiAvatarBadge = UILabel()
    private let assocScroll = UIScrollView()
    private let assocStack = UIStackView()
    private let assocCloseBtn = UIButton(type: .system)
    private var activeSemanticQuery: String?

    // 4. AI Prompt Banner Views
    private let aiBannerContainer = UIView()
    private let aiBannerTitle = UILabel()
    private let aiBannerScroll = UIScrollView()
    private let aiBannerStack = UIStackView()
    private let aiBannerCloseBtn = UIButton(type: .system)

    // 5. Voice Waveform & Transient Notice Overlay
    private let voiceWaveContainer = UIView()
    private var waveBars: [UIView] = []
    private let voiceStatusLabel = UILabel()
    private let stopVoiceButton = UIButton(type: .system)

    private let noticeContainer = UIView()
    private let inlineNoticeLabel = UILabel()
    private let noticeCloseBtn = UIButton(type: .system)
    private var noticeDismissTimer: Timer?

    private let bottomBorder = CALayer()
    private var isDark: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupSubviews()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSubviews() {
        // 1. Idle Toolbar
        addSubview(idleContainer)
        menuCircleBtn.setTitle("CT", for: .normal)
        menuCircleBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        menuCircleBtn.layer.cornerRadius = 15
        menuCircleBtn.addTarget(self, action: #selector(handleMainMenuTap), for: .touchUpInside)
        idleContainer.addSubview(menuCircleBtn)

        toolbarStack.axis = .horizontal
        toolbarStack.distribution = .equalSpacing
        toolbarStack.alignment = .center
        idleContainer.addSubview(toolbarStack)
        rebuildIdleToolbarButtons()

        // 2. Composing Candidates
        composingContainer.isHidden = true
        addSubview(composingContainer)

        candScroll.showsHorizontalScrollIndicator = false
        candScroll.alwaysBounceHorizontal = true
        composingContainer.addSubview(candScroll)

        candStack.axis = .horizontal
        candStack.spacing = 6
        candStack.alignment = .center
        candScroll.addSubview(candStack)

        expandButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        expandButton.addTarget(self, action: #selector(handleExpandTap), for: .touchUpInside)
        composingContainer.addSubview(expandButton)

        // 3. Post-commit Associations
        assocContainer.isHidden = true
        addSubview(assocContainer)

        aiAvatarBadge.text = "AI"
        aiAvatarBadge.font = .systemFont(ofSize: 10, weight: .bold)
        aiAvatarBadge.textAlignment = .center
        aiAvatarBadge.layer.cornerRadius = 12
        aiAvatarBadge.layer.masksToBounds = true
        aiAvatarBadge.isHidden = true
        assocContainer.addSubview(aiAvatarBadge)

        assocScroll.showsHorizontalScrollIndicator = false
        assocScroll.alwaysBounceHorizontal = true
        assocContainer.addSubview(assocScroll)

        assocStack.axis = .horizontal
        assocStack.spacing = 6
        assocStack.alignment = .center
        assocScroll.addSubview(assocStack)

        assocCloseBtn.setImage(UIImage(systemName: "xmark"), for: .normal)
        assocCloseBtn.addTarget(self, action: #selector(handleDismissBanner), for: .touchUpInside)
        assocContainer.addSubview(assocCloseBtn)

        // 4. AI Prompt Banner
        aiBannerContainer.isHidden = true
        addSubview(aiBannerContainer)

        aiBannerTitle.text = "AI 提问"
        aiBannerTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        aiBannerContainer.addSubview(aiBannerTitle)

        aiBannerScroll.showsHorizontalScrollIndicator = false
        aiBannerContainer.addSubview(aiBannerScroll)

        aiBannerStack.axis = .horizontal
        aiBannerStack.spacing = 6
        aiBannerStack.alignment = .center
        aiBannerScroll.addSubview(aiBannerStack)

        aiBannerCloseBtn.setImage(UIImage(systemName: "xmark"), for: .normal)
        aiBannerCloseBtn.addTarget(self, action: #selector(handleDismissBanner), for: .touchUpInside)
        aiBannerContainer.addSubview(aiBannerCloseBtn)

        // 5. Voice Wave Container
        voiceWaveContainer.isHidden = true
        voiceWaveContainer.layer.cornerRadius = 8
        addSubview(voiceWaveContainer)
        for _ in 0..<5 {
            let bar = UIView()
            bar.layer.cornerRadius = 1.5
            voiceWaveContainer.addSubview(bar)
            waveBars.append(bar)
        }
        voiceStatusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        voiceWaveContainer.addSubview(voiceStatusLabel)

        stopVoiceButton.setTitle("完成", for: .normal)
        stopVoiceButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        stopVoiceButton.layer.cornerRadius = 6
        stopVoiceButton.addTarget(self, action: #selector(handleVoiceTap), for: .touchUpInside)
        voiceWaveContainer.addSubview(stopVoiceButton)

        // 6. Notice Container
        noticeContainer.isHidden = true
        addSubview(noticeContainer)
        inlineNoticeLabel.font = .systemFont(ofSize: 11, weight: .medium)
        inlineNoticeLabel.lineBreakMode = .byTruncatingTail
        noticeContainer.addSubview(inlineNoticeLabel)
        noticeCloseBtn.setImage(UIImage(systemName: "xmark"), for: .normal)
        noticeCloseBtn.addTarget(self, action: #selector(hideNotice), for: .touchUpInside)
        noticeContainer.addSubview(noticeCloseBtn)

        layer.addSublayer(bottomBorder)
    }

    public func rebuildIdleToolbarButtons() {
        toolbarStack.arrangedSubviews.forEach {
            toolbarStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        translateBtnRef = nil

        let actions = ClickTypePreferences.shared.toolbarActions
        for act in actions {
            let btn = UIButton(type: .system)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            let symCfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            switch act {
            case "ai_ask":
                btn.setTitle("AI+", for: .normal)
                btn.tag = 1
            case "live_translate":
                if let trImg = UIImage(systemName: "translate", withConfiguration: symCfg) {
                    btn.setImage(trImg, for: .normal)
                } else {
                    btn.setTitle("A⇄", for: .normal)
                }
                btn.tag = 2
                translateBtnRef = btn
            case "clipboard":
                btn.setImage(UIImage(systemName: "doc.on.clipboard", withConfiguration: symCfg), for: .normal)
                btn.tag = 3
            case "emoji":
                btn.setImage(UIImage(systemName: "face.smiling", withConfiguration: symCfg), for: .normal)
                btn.tag = 4
            case "voice":
                btn.setImage(UIImage(systemName: "mic", withConfiguration: symCfg), for: .normal)
                btn.tag = 5
            case "collapse":
                btn.setImage(UIImage(systemName: "chevron.down", withConfiguration: symCfg), for: .normal)
                btn.tag = 6
            default:
                continue
            }
            btn.frame = CGRect(x: 0, y: 0, width: 38, height: 30)
            btn.layer.cornerRadius = 8
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 7, bottom: 4, right: 7)
            btn.addTarget(self, action: #selector(handleToolbarItemTap(_:)), for: .touchUpInside)
            toolbarStack.addArrangedSubview(btn)
        }
        applyTheme(dark: isDark)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        bottomBorder.frame = CGRect(x: 6, y: h - 0.5, width: max(0, w - 12), height: 0.5)

        // 1. Idle Toolbar
        idleContainer.frame = bounds
        menuCircleBtn.frame = CGRect(x: 10, y: (h - 30) / 2, width: 30, height: 30)
        toolbarStack.frame = CGRect(x: 54, y: 0, width: max(0, w - 64), height: h)

        // 2. Composing Candidates
        composingContainer.frame = bounds
        let rightW: CGFloat = 38
        expandButton.frame = CGRect(x: w - rightW - 4, y: (h - 30) / 2, width: rightW, height: 30)
        candScroll.frame = CGRect(x: 8, y: 0, width: max(0, expandButton.frame.minX - 12), height: h)
        let cSize = candStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        candStack.frame = CGRect(x: 0, y: 0, width: cSize.width, height: h)
        candScroll.contentSize = CGSize(width: cSize.width + 8, height: h)

        // 3. Associations
        assocContainer.frame = bounds
        let leftOffset: CGFloat = aiAvatarBadge.isHidden ? 8 : 38
        if !aiAvatarBadge.isHidden {
            aiAvatarBadge.frame = CGRect(x: 8, y: (h - 24) / 2, width: 24, height: 24)
        }
        assocCloseBtn.frame = CGRect(x: w - 36, y: (h - 28) / 2, width: 28, height: 28)
        assocScroll.frame = CGRect(x: leftOffset, y: 0, width: max(0, assocCloseBtn.frame.minX - leftOffset - 4), height: h)
        let aSize = assocStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        assocStack.frame = CGRect(x: 0, y: 0, width: aSize.width, height: h)
        assocScroll.contentSize = CGSize(width: aSize.width + 8, height: h)

        // 4. AI Prompt Banner
        aiBannerContainer.frame = bounds
        aiBannerTitle.frame = CGRect(x: 12, y: 0, width: 52, height: h)
        aiBannerCloseBtn.frame = CGRect(x: w - 36, y: (h - 28) / 2, width: 28, height: 28)
        aiBannerScroll.frame = CGRect(x: 66, y: 0, width: max(0, aiBannerCloseBtn.frame.minX - 70), height: h)
        let bSize = aiBannerStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        aiBannerStack.frame = CGRect(x: 0, y: 0, width: bSize.width, height: h)
        aiBannerScroll.contentSize = CGSize(width: bSize.width + 8, height: h)

        // 5. Voice Wave
        voiceWaveContainer.frame = bounds.insetBy(dx: 6, dy: 4)
        for (idx, bar) in waveBars.enumerated() {
            let bh = bar.bounds.height > 0 ? bar.bounds.height : 8
            bar.frame = CGRect(x: CGFloat(idx) * 6 + 8, y: (voiceWaveContainer.bounds.height - bh) / 2, width: 3, height: bh)
        }
        stopVoiceButton.frame = CGRect(x: voiceWaveContainer.bounds.width - 52, y: (voiceWaveContainer.bounds.height - 26) / 2, width: 46, height: 26)
        voiceStatusLabel.frame = CGRect(x: 44, y: 0, width: max(0, stopVoiceButton.frame.minX - 50), height: voiceWaveContainer.bounds.height)

        // 6. Notice
        noticeContainer.frame = bounds
        noticeCloseBtn.frame = CGRect(x: w - 34, y: (h - 26) / 2, width: 26, height: 26)
        inlineNoticeLabel.frame = CGRect(x: 12, y: 0, width: max(0, noticeCloseBtn.frame.minX - 16), height: h)
    }

    public func applyTheme(dark: Bool) {
        self.isDark = dark
        let bg = ClickTypePalette.keyboardBackground(dark: dark)
        let fg = ClickTypePalette.keyForeground(dark: dark)
        backgroundColor = bg
        noticeContainer.backgroundColor = bg
        voiceWaveContainer.backgroundColor = ClickTypePalette.letterKeyBackground(dark: dark)
        bottomBorder.backgroundColor = ClickTypePalette.divider(dark: dark).cgColor

        menuCircleBtn.backgroundColor = ClickTypePalette.toolbarCircleBackground(dark: dark)
        menuCircleBtn.setTitleColor(fg, for: .normal)

        for case let btn as UIButton in toolbarStack.arrangedSubviews {
            btn.tintColor = fg
            btn.setTitleColor(fg, for: .normal)
        }
        updateToolbarHighlights()

        expandButton.tintColor = fg
        assocCloseBtn.tintColor = ClickTypePalette.mutedForeground(dark: dark)
        aiBannerCloseBtn.tintColor = ClickTypePalette.mutedForeground(dark: dark)
        aiBannerTitle.textColor = fg

        aiAvatarBadge.backgroundColor = ClickTypePalette.returnKeyBackground(dark: dark)
        aiAvatarBadge.textColor = ClickTypePalette.returnKeyForeground(dark: dark)

        voiceStatusLabel.textColor = fg
        for bar in waveBars {
            bar.backgroundColor = fg
        }
        stopVoiceButton.backgroundColor = ClickTypePalette.returnKeyBackground(dark: dark)
        stopVoiceButton.setTitleColor(ClickTypePalette.returnKeyForeground(dark: dark), for: .normal)

        inlineNoticeLabel.textColor = fg
        noticeCloseBtn.tintColor = ClickTypePalette.mutedForeground(dark: dark)
    }

    private func updateToolbarHighlights() {
        let fg = ClickTypePalette.keyForeground(dark: isDark)
        let activeBg = ClickTypePalette.returnKeyBackground(dark: isDark)
        let activeFg = ClickTypePalette.returnKeyForeground(dark: isDark)

        menuCircleBtn.backgroundColor = isMainMenuOpen ? activeBg : ClickTypePalette.toolbarCircleBackground(dark: isDark)
        menuCircleBtn.setTitleColor(isMainMenuOpen ? activeFg : fg, for: .normal)

        if let trBtn = translateBtnRef {
            trBtn.backgroundColor = isLiveTranslateActive ? activeBg : .clear
            trBtn.setTitleColor(isLiveTranslateActive ? activeFg : fg, for: .normal)
        }
    }

    private func switchVisibleContainer(_ mode: BarMode) {
        self.barMode = mode
        idleContainer.isHidden = (mode != .idleToolbar)
        composingContainer.isHidden = (mode != .composingCandidates)
        assocContainer.isHidden = (mode != .postCommitAssociations)
        aiBannerContainer.isHidden = (mode != .aiPromptBanner)
    }

    public func showIdleToolbar() {
        isDrawerExpanded = false
        switchVisibleContainer(.idleToolbar)
        setNeedsLayout()
    }

    public func updateCandidates(_ candidates: [ClickTypeCandidate], drawerExpanded: Bool) {
        self.isDrawerExpanded = drawerExpanded
        self.currentCandidates = candidates

        candStack.arrangedSubviews.forEach {
            candStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if candidates.isEmpty {
            if barMode == .composingCandidates {
                showIdleToolbar()
            }
            return
        }

        hideNotice()
        switchVisibleContainer(.composingCandidates)
        let chevronName = drawerExpanded ? "chevron.up" : "chevron.down"
        expandButton.setImage(UIImage(systemName: chevronName), for: .normal)

        for (idx, cand) in candidates.prefix(18).enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.setTitle(cand.word, for: .normal)
            let isFirst = (idx == 0 && !cand.isPrediction)
            btn.titleLabel?.font = .systemFont(ofSize: 16, weight: isFirst ? .semibold : .regular)
            btn.setTitleColor(
                isFirst ? ClickTypePalette.firstCandidateForeground(dark: isDark)
                        : ClickTypePalette.keyForeground(dark: isDark),
                for: .normal
            )
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            if isFirst {
                btn.backgroundColor = ClickTypePalette.firstCandidatePillBackground(dark: isDark)
                btn.layer.cornerRadius = 8
            }
            btn.addTarget(self, action: #selector(handleCandBtn(_:)), for: .touchUpInside)
            candStack.addArrangedSubview(btn)
        }
        candScroll.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    public func showPostCommitAssociations(items: [String], semanticAIQuery: String?) {
        guard !items.isEmpty || semanticAIQuery != nil else {
            showIdleToolbar()
            return
        }
        self.activeSemanticQuery = semanticAIQuery
        aiAvatarBadge.isHidden = (semanticAIQuery == nil)

        assocStack.arrangedSubviews.forEach {
            assocStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        var slotIndex = 0
        var insertedAICapsule = false

        func appendAICapsuleIfNeeded(_ query: String) {
            let cap = UIButton(type: .system)
            let shortQ = query.count > 10 ? String(query.prefix(10)) + "…" : query
            cap.setTitle("AI+ \(shortQ)", for: .normal)
            cap.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            cap.backgroundColor = ClickTypePalette.returnKeyBackground(dark: isDark)
            cap.setTitleColor(ClickTypePalette.returnKeyForeground(dark: isDark), for: .normal)
            cap.layer.cornerRadius = 13
            cap.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            cap.addTarget(self, action: #selector(handleSemanticAITap), for: .touchUpInside)
            assocStack.addArrangedSubview(cap)
            insertedAICapsule = true
        }

        for word in items {
            if slotIndex == 2, let q = semanticAIQuery, !insertedAICapsule {
                appendAICapsuleIfNeeded(q)
            }
            let btn = UIButton(type: .system)
            btn.setTitle(word, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .regular)
            btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark).withAlphaComponent(isDark ? 0.55 : 0.7)
            btn.layer.cornerRadius = 8
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.addTarget(self, action: #selector(handleAssocTap(_:)), for: .touchUpInside)
            assocStack.addArrangedSubview(btn)
            slotIndex += 1
        }
        if let q = semanticAIQuery, !insertedAICapsule {
            appendAICapsuleIfNeeded(q)
        }

        assocScroll.setContentOffset(.zero, animated: false)
        switchVisibleContainer(.postCommitAssociations)
        setNeedsLayout()
    }

    public func showAIPromptBanner(query: String) {
        aiBannerStack.arrangedSubviews.forEach {
            aiBannerStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let suggestions = ClickTypeOfflineAssistant.responses(for: query)
        for item in suggestions {
            let btn = UIButton(type: .system)
            let preview = item.text.count > 18 ? String(item.text.prefix(18)) + "…" : item.text
            btn.setTitle("[\(item.badge)] \(preview)", for: .normal)
            btn.accessibilityValue = item.text
            btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
            btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
            btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
            btn.layer.cornerRadius = 13
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.addTarget(self, action: #selector(handleAIResponseTap(_:)), for: .touchUpInside)
            aiBannerStack.addArrangedSubview(btn)
        }

        aiBannerScroll.setContentOffset(.zero, animated: false)
        switchVisibleContainer(.aiPromptBanner)
        setNeedsLayout()
    }

    public func updateDictationState(_ state: OfflineWebAudioDictationController.State) {
        switch state {
        case .idle:
            voiceWaveContainer.isHidden = true
        case .starting:
            hideNotice()
            voiceWaveContainer.isHidden = false
            voiceStatusLabel.text = "正在拉起端侧麦克风…"
        case .listening(let rms):
            hideNotice()
            voiceWaveContainer.isHidden = false
            voiceStatusLabel.text = "端侧听写中 · 说话即上屏"
            let clamped = CGFloat(min(1.0, max(0.08, rms * 9.0)))
            let factors: [CGFloat] = [0.55, 0.85, 1.0, 0.78, 0.52]
            for (i, bar) in waveBars.enumerated() {
                let targetH = max(5, 22 * clamped * factors[i])
                bar.bounds.size.height = targetH
            }
            setNeedsLayout()
        case .unavailable(let reason):
            voiceWaveContainer.isHidden = true
            showTransientNotice(reason)
        }
    }

    public func showTransientNotice(_ message: String) {
        noticeDismissTimer?.invalidate()
        inlineNoticeLabel.text = message
        noticeContainer.isHidden = false
        noticeDismissTimer = Timer.scheduledTimer(withTimeInterval: 4.2, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hideNotice()
            }
        }
    }

    @objc public func hideNotice() {
        noticeDismissTimer?.invalidate()
        noticeDismissTimer = nil
        noticeContainer.isHidden = true
    }

    @objc private func handleMainMenuTap() {
        ClickTypeHaptics.shared.functionTap()
        onToolbarAction?(.mainMenu)
    }

    @objc private func handleToolbarItemTap(_ sender: UIButton) {
        ClickTypeHaptics.shared.functionTap()
        switch sender.tag {
        case 1: onToolbarAction?(.aiAsk)
        case 2: onToolbarAction?(.liveTranslate)
        case 3: onToolbarAction?(.clipboard)
        case 4: onToolbarAction?(.emoji)
        case 5: onToolbarAction?(.voice)
        case 6: onToolbarAction?(.collapseKeyboard)
        default: break
        }
    }

    @objc private func handleCandBtn(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < currentCandidates.count else { return }
        onSelectCandidate?(idx, currentCandidates[idx])
    }

    @objc private func handleAssocTap(_ sender: UIButton) {
        if let txt = sender.title(for: .normal), !txt.isEmpty {
            ClickTypeHaptics.shared.commitTap()
            onSelectAssociation?(txt)
        }
    }

    @objc private func handleSemanticAITap() {
        if let q = activeSemanticQuery {
            ClickTypeHaptics.shared.functionTap()
            onTapSemanticAICapsule?(q)
        }
    }

    @objc private func handleAIResponseTap(_ sender: UIButton) {
        if let full = sender.accessibilityValue, !full.isEmpty {
            ClickTypeHaptics.shared.commitTap()
            onSelectAIResponse?(full)
        }
    }

    @objc private func handleDismissBanner() {
        ClickTypeHaptics.shared.selectionTick()
        onDismissBannerOrAssociations?()
    }

    @objc private func handleVoiceTap() {
        ClickTypeHaptics.shared.commitTap()
        onTapVoiceButton?()
    }

    @objc private func handleExpandTap() {
        ClickTypeHaptics.shared.functionTap()
        isDrawerExpanded.toggle()
        onToggleDrawer?(isDrawerExpanded)
    }
}

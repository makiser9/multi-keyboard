import UIKit

/// 候选栏 + 离线语音声波指示 + 轻提示。
///
/// 所有可见性由单一的 `render()` 根据当前状态统一推导，避免各入口分别显隐控件造成的残留状态。
/// 优先级：听写中 > 候选词 > 轻提示 > 空闲（主题按钮 + 麦克风）。
@MainActor
public final class CandidateBarAndWaveView: UIView {

    public var onSelectCandidate: ((Int) -> Void)?
    public var onTapVoiceButton: (() -> Void)?
    public var onToggleDrawer: (() -> Void)?
    public var onTapThemeButton: (() -> Void)?
    /// 上屏后的联想词：右侧显示 ×，轻点清除
    public var onDismissPredictions: (() -> Void)?

    /// 语音模块在偏好中关闭时隐藏麦克风入口
    public var showsVoiceButton: Bool = true { didSet { if oldValue != showsVoiceButton { render() } } }

    private let scrollView = UIScrollView()
    private var candidateButtons: [UIButton] = []
    private let pinyinLabel = UILabel()
    private let themeButton = UIButton(type: .system)
    private let voiceButton = UIButton(type: .system)
    private let expandButton = UIButton(type: .system)
    private let expandSeparator = UIView()
    private let noticeLabel = UILabel()

    // 离线语音声波状态条
    private let voiceContainer = UIView()
    private var waveBars: [UIView] = []
    private var waveLevels: [CGFloat] = [0.3, 0.3, 0.3, 0.3, 0.3]
    private let voiceStatusLabel = UILabel()
    private let stopVoiceButton = HitOutsetButton(type: .system)

    // MARK: - State
    private var theme = ClickTypeTheme.resolve(id: .carbon, dark: true)
    private var themeApplied = false
    private var candidates: [ClickTypeCandidate] = []
    private var pinyin: String = ""
    private var drawerExpanded: Bool = false
    private var isListening: Bool = false
    private var noticeText: String?
    private var noticeToken: Int = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupSubviews()
        render()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSubviews() {
        backgroundColor = .clear

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        addSubview(scrollView)

        pinyinLabel.lineBreakMode = .byTruncatingHead
        addSubview(pinyinLabel)

        themeButton.accessibilityLabel = "切换主题"
        themeButton.addTarget(self, action: #selector(handleThemeTap), for: .touchUpInside)
        addSubview(themeButton)

        voiceButton.accessibilityLabel = "离线语音输入"
        voiceButton.addTarget(self, action: #selector(handleVoiceTap), for: .touchUpInside)
        addSubview(voiceButton)

        expandButton.accessibilityLabel = "展开更多候选"
        expandButton.addTarget(self, action: #selector(handleExpandTap), for: .touchUpInside)
        addSubview(expandButton)
        addSubview(expandSeparator)

        noticeLabel.numberOfLines = 2
        noticeLabel.adjustsFontSizeToFitWidth = true
        noticeLabel.minimumScaleFactor = 0.8
        noticeLabel.lineBreakMode = .byTruncatingTail
        addSubview(noticeLabel)

        addSubview(voiceContainer)
        for _ in 0..<5 {
            let bar = UIView()
            bar.layer.cornerRadius = 1.5
            voiceContainer.addSubview(bar)
            waveBars.append(bar)
        }
        voiceContainer.addSubview(voiceStatusLabel)

        stopVoiceButton.setTitle("完成", for: .normal)
        stopVoiceButton.layer.cornerRadius = 4
        stopVoiceButton.layer.cornerCurve = .continuous
        stopVoiceButton.addTarget(self, action: #selector(handleVoiceTap), for: .touchUpInside)
        voiceContainer.addSubview(stopVoiceButton)
    }

    // MARK: - Public API
    public func applyTheme(_ theme: ClickTypeTheme) {
        // 主题未变时不重建候选按钮，避免打断正在进行的点按
        if themeApplied && theme.id == self.theme.id && theme.isDark == self.theme.isDark { return }
        themeApplied = true
        self.theme = theme

        // 字体与图标线宽随主题变化
        pinyinLabel.font = theme.font(ofSize: 12, weight: .medium)
        noticeLabel.font = theme.font(ofSize: 13)
        voiceStatusLabel.font = theme.font(ofSize: 14)
        stopVoiceButton.titleLabel?.font = theme.font(ofSize: 14, weight: .medium)
        let iconConfig = theme.symbolConfiguration(pointSize: 18)
        themeButton.setImage(UIImage(systemName: "paintpalette", withConfiguration: iconConfig), for: .normal)
        voiceButton.setImage(UIImage(systemName: "mic", withConfiguration: iconConfig), for: .normal)

        pinyinLabel.textColor = theme.secondaryText
        noticeLabel.textColor = theme.keyText
        themeButton.tintColor = theme.secondaryText
        voiceButton.tintColor = theme.secondaryText
        expandButton.tintColor = theme.secondaryText
        expandSeparator.backgroundColor = theme.separator

        voiceStatusLabel.textColor = theme.keyText
        for bar in waveBars {
            bar.backgroundColor = theme.accent
        }
        // 「完成」不做成色块：细线框 + 强调色文字
        stopVoiceButton.backgroundColor = .clear
        stopVoiceButton.layer.borderWidth = 0.5
        stopVoiceButton.layer.borderColor = theme.separator.cgColor
        stopVoiceButton.setTitleColor(theme.accent, for: .normal)

        rebuildCandidateButtons()
        setNeedsLayout()
    }

    public func setCandidates(_ candidates: [ClickTypeCandidate], pinyin: String, drawerExpanded: Bool) {
        let wordsChanged = candidates != self.candidates
        self.candidates = candidates
        self.pinyin = pinyin
        self.drawerExpanded = drawerExpanded
        if wordsChanged {
            rebuildCandidateButtons()
            // 候选更新后回到最左侧，避免停留在上一组候选的滚动位置
            scrollView.setContentOffset(.zero, animated: false)
        }
        render()
    }

    public func setDictationState(_ state: OfflineWebAudioDictationController.State) {
        switch state {
        case .idle, .unavailable:
            isListening = false
        case .starting:
            isListening = true
            voiceStatusLabel.text = "正在启动离线听写…"
            waveLevels = [0.3, 0.3, 0.3, 0.3, 0.3]
        case .listening(let rms):
            isListening = true
            voiceStatusLabel.text = "正在聆听 · 本机离线识别"
            let level = CGFloat(min(1.0, max(0.08, rms * 8.0)))
            let shape: [CGFloat] = [0.55, 0.85, 1.0, 0.75, 0.5]
            waveLevels = shape.map { max(0.2, $0 * level) }
        }
        render()
    }

    /// 在候选栏内展示一条轻提示，到时自动消失；期间用户开始输入则候选词优先显示
    public func showNotice(_ text: String, duration: TimeInterval = 4.0) {
        noticeText = text
        noticeToken += 1
        let token = noticeToken
        render()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.noticeToken == token else { return }
            self.noticeText = nil
            self.render()
        }
    }

    // MARK: - Rendering
    private var isPredictionOnly: Bool {
        !candidates.isEmpty && candidates.allSatisfy { $0.isPrediction }
    }

    private func render() {
        let hasCandidates = !candidates.isEmpty
        let showCandidates = !isListening && hasCandidates
        let showNotice = !isListening && !hasCandidates && noticeText != nil
        let idle = !isListening && !hasCandidates && !showNotice

        voiceContainer.isHidden = !isListening
        scrollView.isHidden = !showCandidates
        pinyinLabel.isHidden = !showCandidates || pinyin.isEmpty
        pinyinLabel.text = pinyin
        expandButton.isHidden = !showCandidates
        expandSeparator.isHidden = !showCandidates
        noticeLabel.isHidden = !showNotice
        noticeLabel.text = noticeText
        themeButton.isHidden = !idle
        voiceButton.isHidden = !(idle || showNotice) || !showsVoiceButton

        let icon = isPredictionOnly ? "xmark" : (drawerExpanded ? "chevron.up" : "chevron.down")
        let config = UIImage.SymbolConfiguration(pointSize: isPredictionOnly ? 13 : 15, weight: theme.symbolWeight)
        expandButton.setImage(UIImage(systemName: icon, withConfiguration: config), for: .normal)
        expandButton.accessibilityLabel = isPredictionOnly ? "关闭联想" : "展开更多候选"

        setNeedsLayout()
    }

    private func rebuildCandidateButtons() {
        candidateButtons.forEach { $0.removeFromSuperview() }
        candidateButtons.removeAll(keepingCapacity: true)

        for (idx, cand) in candidates.prefix(16).enumerated() {
            let isPrimary = (idx == 0 && !cand.isPrediction)
            var config = UIButton.Configuration.plain()
            config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 11, bottom: 4, trailing: 11)
            var title = AttributedString(cand.word)
            // 候选词用思源宋体；首选靠底色块区分，不靠字重
            title.font = theme.serifFont(ofSize: 19)
            title.foregroundColor = cand.isPrediction ? theme.secondaryText : theme.keyText
            config.attributedTitle = title
            config.titleLineBreakMode = .byClipping
            if isPrimary {
                config.background.backgroundColor = theme.candidateHighlightFill
                config.background.cornerRadius = max(2, theme.keyCornerRadius)
                if theme.keyStrokeWidth > 0 {
                    config.background.strokeColor = theme.keyStroke
                    config.background.strokeWidth = theme.keyStrokeWidth
                }
            }
            let btn = UIButton(configuration: config)
            btn.tag = cand.id
            btn.addTarget(self, action: #selector(handleCandBtn(_:)), for: .touchUpInside)
            scrollView.addSubview(btn)
            candidateButtons.append(btn)
        }
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        let side: CGFloat = 44

        themeButton.frame = CGRect(x: 2, y: 0, width: side, height: h)
        let rightFrame = CGRect(x: w - side - 2, y: 0, width: side, height: h)
        voiceButton.frame = rightFrame
        expandButton.frame = rightFrame
        expandSeparator.frame = CGRect(x: rightFrame.minX, y: h * 0.28, width: 0.5, height: h * 0.44)

        // 候选区：有拼音串时上方留出一行小字，候选词整体下移
        let hasPinyin = !pinyinLabel.isHidden
        let rowTop: CGFloat = hasPinyin ? 14 : 5
        let rowH = max(20, h - rowTop - (hasPinyin ? 3 : 5))
        scrollView.frame = CGRect(x: 0, y: 0, width: max(0, rightFrame.minX), height: h)
        pinyinLabel.frame = CGRect(x: 14, y: 2, width: max(0, rightFrame.minX - 20), height: 13)

        var x: CGFloat = 6
        for btn in candidateButtons {
            let fit = btn.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: rowH))
            // 热区不小于 44×44pt：按钮占满候选栏全高，底色块只画在文字那一行
            let bw = max(44, ceil(fit.width))
            btn.frame = CGRect(x: x, y: 0, width: bw, height: h)
            let bottomInset = max(0, h - rowTop - rowH)
            if var config = btn.configuration {
                config.background.backgroundInsets = NSDirectionalEdgeInsets(top: rowTop, leading: 0, bottom: bottomInset, trailing: 0)
                config.contentInsets = NSDirectionalEdgeInsets(top: rowTop + 4, leading: 11, bottom: bottomInset + 4, trailing: 11)
                btn.configuration = config
            }
            x += bw + 2
        }
        scrollView.contentSize = CGSize(width: x + 6, height: h)

        let noticeMaxX = voiceButton.isHidden ? (w - 14) : rightFrame.minX
        noticeLabel.frame = CGRect(x: 14, y: 0, width: max(0, noticeMaxX - 14), height: h)

        voiceContainer.frame = bounds
        let barW: CGFloat = 3
        let barGap: CGFloat = 3
        let maxBarH = min(22, h - 14)
        for (idx, bar) in waveBars.enumerated() {
            let bh = max(4, maxBarH * waveLevels[idx])
            bar.frame = CGRect(x: 16 + CGFloat(idx) * (barW + barGap), y: (h - bh) / 2, width: barW, height: bh)
        }
        let stopW: CGFloat = 56
        stopVoiceButton.frame = CGRect(x: w - stopW - 10, y: (h - 28) / 2, width: stopW, height: 28)
        // 看上去 28pt 高，可点范围向上下各扩 8pt，凑满 44pt
        stopVoiceButton.hitOutset = UIEdgeInsets(top: -8, left: -6, bottom: -8, right: -6)
        let labelX: CGFloat = 16 + 5 * (barW + barGap) + 8
        voiceStatusLabel.frame = CGRect(x: labelX, y: 0, width: max(0, stopVoiceButton.frame.minX - labelX - 8), height: h)
    }

    // MARK: - Actions
    @objc private func handleCandBtn(_ sender: UIButton) {
        onSelectCandidate?(sender.tag)
    }

    @objc private func handleVoiceTap() {
        onTapVoiceButton?()
    }

    @objc private func handleExpandTap() {
        if isPredictionOnly {
            onDismissPredictions?()
        } else {
            onToggleDrawer?()
        }
    }

    @objc private func handleThemeTap() {
        onTapThemeButton?()
    }
}

/// 外观尺寸不变、可点范围向外扩的按钮（`hitOutset` 取负值表示向外扩）
final class HitOutsetButton: UIButton {
    var hitOutset: UIEdgeInsets = .zero

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: hitOutset).contains(point)
    }
}

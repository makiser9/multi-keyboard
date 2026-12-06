import UIKit

/// 极简候选栏 + 离线语音声波律动指示器 + 多列候选展开抽屉（100% 遵循素白/墨黑 Zinc 规范）
@MainActor
public final class CandidateBarAndWaveView: UIView {

    public enum CandidateFilter {
        case all, singleChar, phrase
    }

    public var onSelectCandidate: ((Int) -> Void)?
    public var onTapVoiceButton: (() -> Void)?
    public var onToggleDrawer: ((Bool) -> Void)?

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let idleHintLabel = UILabel()
    private let pinyinBadge = UILabel()
    private let voiceButton = UIButton(type: .system)
    private let expandButton = UIButton(type: .system)
    private let bottomBorder = CALayer()

    // 离线语音声波状态条
    private let voiceWaveContainer = UIView()
    private var waveBars: [UIView] = []
    private let voiceStatusLabel = UILabel()
    private let stopVoiceButton = UIButton(type: .system)

    // 页内轻量引导条（未开启完全访问或离线包未下载时优雅展示，不阻塞打字）
    private let inlineNoticeLabel = UILabel()

    private(set) var isDrawerExpanded: Bool = false
    private var isDark: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupSubviews()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSubviews() {
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        addSubview(scrollView)

        stackView.axis = .horizontal
        stackView.spacing = 4
        stackView.alignment = .center
        scrollView.addSubview(stackView)

        idleHintLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        idleHintLabel.text = "本地词库就绪 · 0ms 延迟"
        addSubview(idleHintLabel)

        pinyinBadge.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        pinyinBadge.layer.cornerRadius = 5
        pinyinBadge.layer.masksToBounds = true
        pinyinBadge.textAlignment = .center
        pinyinBadge.isHidden = true
        addSubview(pinyinBadge)

        voiceButton.setImage(UIImage(systemName: "mic"), for: .normal)
        voiceButton.addTarget(self, action: #selector(handleVoiceTap), for: .touchUpInside)
        addSubview(voiceButton)

        expandButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        expandButton.isHidden = true
        expandButton.addTarget(self, action: #selector(handleExpandTap), for: .touchUpInside)
        addSubview(expandButton)

        // 极简离线声波容器
        voiceWaveContainer.isHidden = true
        addSubview(voiceWaveContainer)
        for _ in 0..<5 {
            let bar = UIView()
            bar.layer.cornerRadius = 1.5
            voiceWaveContainer.addSubview(bar)
            waveBars.append(bar)
        }
        voiceStatusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        voiceStatusLabel.text = "端侧离线听写中 · 自动标点"
        voiceWaveContainer.addSubview(voiceStatusLabel)

        stopVoiceButton.setTitle("完成", for: .normal)
        stopVoiceButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        stopVoiceButton.layer.cornerRadius = 6
        stopVoiceButton.addTarget(self, action: #selector(handleVoiceTap), for: .touchUpInside)
        voiceWaveContainer.addSubview(stopVoiceButton)

        inlineNoticeLabel.font = .systemFont(ofSize: 11, weight: .regular)
        inlineNoticeLabel.numberOfLines = 1
        inlineNoticeLabel.lineBreakMode = .byTruncatingTail
        inlineNoticeLabel.isHidden = true
        addSubview(inlineNoticeLabel)

        layer.addSublayer(bottomBorder)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        bottomBorder.frame = CGRect(x: 6, y: h - 0.5, width: max(0, w - 12), height: 0.5)

        let rightBtnFrame = CGRect(x: w - 34, y: (h - 28) / 2, width: 28, height: 28)
        voiceButton.frame = rightBtnFrame
        expandButton.frame = rightBtnFrame

        let badgeW = pinyinBadge.isHidden ? 0 : min(120, pinyinBadge.intrinsicContentSize.width + 14)
        if badgeW > 0 {
            pinyinBadge.frame = CGRect(x: rightBtnFrame.minX - badgeW - 4, y: (h - 22) / 2, width: badgeW, height: 22)
        }

        let scrollMaxX = (badgeW > 0 ? pinyinBadge.frame.minX : rightBtnFrame.minX) - 6
        scrollView.frame = CGRect(x: 6, y: 0, width: max(0, scrollMaxX - 6), height: h)
        idleHintLabel.frame = CGRect(x: 10, y: 0, width: max(0, scrollMaxX - 12), height: h)
        inlineNoticeLabel.frame = CGRect(x: 10, y: 0, width: max(0, rightBtnFrame.minX - 14), height: h)

        let contentSize = stackView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        stackView.frame = CGRect(x: 0, y: 0, width: contentSize.width, height: h)
        scrollView.contentSize = CGSize(width: contentSize.width, height: h)

        voiceWaveContainer.frame = bounds.insetBy(dx: 8, dy: 4)
        for (idx, bar) in waveBars.enumerated() {
            let bh = bar.bounds.height > 0 ? bar.bounds.height : 8
            bar.frame = CGRect(x: CGFloat(idx) * 6 + 4, y: (voiceWaveContainer.bounds.height - bh) / 2, width: 3, height: bh)
        }
        stopVoiceButton.frame = CGRect(x: voiceWaveContainer.bounds.width - 46, y: (voiceWaveContainer.bounds.height - 24) / 2, width: 44, height: 24)
        voiceStatusLabel.frame = CGRect(x: 40, y: 0, width: max(0, stopVoiceButton.frame.minX - 46), height: voiceWaveContainer.bounds.height)
    }

    public func applyTheme(dark: Bool) {
        self.isDark = dark
        backgroundColor = ClickTypePalette.keyboardBackground(dark: dark)
        bottomBorder.backgroundColor = ClickTypePalette.divider(dark: dark).cgColor
        idleHintLabel.textColor = ClickTypePalette.mutedForeground(dark: dark)
        inlineNoticeLabel.textColor = ClickTypePalette.keyForeground(dark: dark)

        pinyinBadge.backgroundColor = ClickTypePalette.returnKeyBackground(dark: dark)
        pinyinBadge.textColor = ClickTypePalette.returnKeyForeground(dark: dark)

        let iconTint = ClickTypePalette.keyForeground(dark: dark)
        voiceButton.tintColor = iconTint
        expandButton.tintColor = iconTint

        voiceStatusLabel.textColor = iconTint
        for bar in waveBars {
            bar.backgroundColor = iconTint
        }
        stopVoiceButton.backgroundColor = ClickTypePalette.returnKeyBackground(dark: dark)
        stopVoiceButton.setTitleColor(ClickTypePalette.returnKeyForeground(dark: dark), for: .normal)
    }

    public func updateCandidates(_ candidates: [ClickTypeCandidate], segmentedPinyin: String, drawerExpanded: Bool) {
        self.isDrawerExpanded = drawerExpanded
        inlineNoticeLabel.isHidden = true

        stackView.arrangedSubviews.forEach {
            stackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if candidates.isEmpty {
            idleHintLabel.isHidden = false
            scrollView.isHidden = true
            pinyinBadge.isHidden = true
            expandButton.isHidden = true
            voiceButton.isHidden = false
        } else {
            idleHintLabel.isHidden = true
            scrollView.isHidden = false
            voiceButton.isHidden = true
            expandButton.isHidden = false
            let chevronName = drawerExpanded ? "chevron.up" : "chevron.down"
            expandButton.setImage(UIImage(systemName: chevronName), for: .normal)

            if !segmentedPinyin.isEmpty {
                pinyinBadge.text = segmentedPinyin
                pinyinBadge.isHidden = false
            } else {
                pinyinBadge.isHidden = true
            }

            for (idx, cand) in candidates.prefix(12).enumerated() {
                let btn = UIButton(type: .system)
                btn.tag = cand.id
                btn.setTitle(cand.word, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 15, weight: idx == 0 && !cand.isPrediction ? .medium : .regular)
                btn.setTitleColor(ClickTypePalette.keyForeground(dark: isDark), for: .normal)
                btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                if idx == 0 && !cand.isPrediction {
                    btn.backgroundColor = ClickTypePalette.letterKeyBackground(dark: isDark)
                    btn.layer.cornerRadius = 6
                }
                btn.addTarget(self, action: #selector(handleCandBtn(_:)), for: .touchUpInside)
                stackView.addArrangedSubview(btn)
            }
        }
        setNeedsLayout()
    }

    public func updateDictationState(_ state: OfflineWebAudioDictationController.State) {
        switch state {
        case .idle:
            voiceWaveContainer.isHidden = true
        case .starting:
            voiceWaveContainer.isHidden = false
            idleHintLabel.isHidden = true
            scrollView.isHidden = true
            voiceButton.isHidden = true
            voiceStatusLabel.text = "正在启动本机离线听写…"
        case .listening(let rms):
            voiceWaveContainer.isHidden = false
            idleHintLabel.isHidden = true
            scrollView.isHidden = true
            voiceButton.isHidden = true
            voiceStatusLabel.text = "端侧离线听写中 · 0 字节联网"
            let clamped = CGFloat(min(1.0, max(0.05, rms * 8.0)))
            let factors: [CGFloat] = [0.55, 0.85, 1.0, 0.75, 0.5]
            for (i, bar) in waveBars.enumerated() {
                let targetH = max(5, 22 * clamped * factors[i])
                bar.bounds.size.height = targetH
            }
            setNeedsLayout()
        case .unavailable(let reason):
            voiceWaveContainer.isHidden = true
            idleHintLabel.isHidden = true
            inlineNoticeLabel.text = reason
            inlineNoticeLabel.isHidden = false
            voiceButton.isHidden = false
        }
    }

    @objc private func handleCandBtn(_ sender: UIButton) {
        onSelectCandidate?(sender.tag)
    }

    @objc private func handleVoiceTap() {
        onTapVoiceButton?()
    }

    @objc private func handleExpandTap() {
        isDrawerExpanded.toggle()
        onToggleDrawer?(isDrawerExpanded)
    }
}

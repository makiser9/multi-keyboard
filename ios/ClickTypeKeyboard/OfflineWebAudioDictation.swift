import UIKit
import WebKit
import Speech
import AVFoundation

/// ClickType — 免跳转端侧键盘语音转文字与 AI 录音笔采集模块
/// 架构原理：
/// 1. 借道 1x1 pt (`alpha = 0.01`) 透明 WKWebView（WebKit 独立进程驻留窗口层级防节流挂起）
///    通过本地虚拟安全源 `https://clicktype-dictation.invalid/` 设置 `navigator.audioSession.type = 'play-and-record'`
///    并调用 `getUserMedia` 采集单声道音频、盒式抗混叠降采样为 16kHz Int16 PCM；
/// 2. 通过 `WKScriptMessageHandler` 分块回传键盘扩展 Swift 层（附带 0.8s 原生心跳与 2.2s 超时自断麦看门狗，键盘收起必断麦）；
/// 3. 喂入 `SFSpeechAudioBufferRecognitionRequest`，优先启用 `requiresOnDeviceRecognition = true` 与 `addsPunctuation = true`；
/// 4. 采用最长公共前缀（LCP）增量差分写回 `UITextDocumentProxy`，完美兼容自动标点回改。
@MainActor
public final class OfflineWebAudioDictationController: NSObject {

    public enum State: Equatable {
        case idle
        case starting
        case listening(rms: Float)
        case unavailable(reason: String)
    }

    /// 模块化插件总开关：关闭后完全不初始化 WebKit 采音桥，主键盘保持最纯粹零权限态
    public var isModuleEnabled: Bool = true {
        didSet {
            if !isModuleEnabled {
                teardownWebBridge()
            }
        }
    }

    public var onStateChange: ((State) -> Void)?
    public var onPartialDeltaText: ((String) -> Void)?
    /// 支持自动标点回改的 LCP 差分回调：(需回删字符数, 新增插入文本)
    public var onTranscriptDiff: ((_ deleteBackwardCount: Int, _ insertText: String) -> Void)?
    /// 完整当前句回调（供 AI 录音笔面板实时预览与归档）
    public var onFullTranscriptUpdate: ((_ fullText: String, _ isFinal: Bool) -> Void)?

    public private(set) var isRecording: Bool = false

    private weak var hostView: UIView?
    private var webView: WKWebView?
    private var heartbeatTimer: Timer?
    private var startupTimeoutTimer: Timer?
    private var lifecycleObservers: [NSObjectProtocol] = []

    private var speechRecognizer: SFSpeechRecognizer?
    private var localeIdentifier: String
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var lastCommittedTranscript: String = ""
    private var isPageLoaded: Bool = false
    private var pendingStartAfterLoad: Bool = false
    private var didFallbackFromOnDevice: Bool = false

    private let pcmFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: true
    )!

    public static let virtualSecureOriginHost = "clicktype-dictation.invalid"
    private static let messageHandlerName = "clicktypeAudioBridge"

    public init(localeIdentifier: String = "zh-CN") {
        self.localeIdentifier = localeIdentifier
        self.speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        super.init()

        let names: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            Notification.Name.NSExtensionHostWillResignActive,
            Notification.Name.NSExtensionHostDidEnterBackground
        ]
        for name in names {
            let obs = NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.stopDictation()
                }
            }
            lifecycleObservers.append(obs)
        }
    }

    deinit {
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        heartbeatTimer?.invalidate()
        startupTimeoutTimer?.invalidate()
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
    }

    public func setLocale(_ identifier: String) {
        guard identifier != localeIdentifier else { return }
        let wasRecording = isRecording
        if wasRecording {
            stopDictation()
        }
        localeIdentifier = identifier
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier))
    }

    /// 挂载 1x1 pt (`alpha = 0.01`) 透明 WKWebView 到键盘主视图（保持在窗口层级且不可 isHidden，避免被 WebKit 节流挂起）
    public func attachIfNeeded(to containerView: UIView) {
        guard isModuleEnabled else { return }
        self.hostView = containerView
        if let existing = webView {
            if existing.superview !== containerView {
                containerView.addSubview(existing)
                containerView.sendSubviewToBack(existing)
            }
            return
        }

        let contentController = WKUserContentController()
        contentController.add(WeakScriptHandler(target: self), name: Self.messageHandlerName)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        wv.alpha = 0.01
        wv.isOpaque = false
        wv.isHidden = false
        wv.isUserInteractionEnabled = false
        wv.accessibilityElementsHidden = true
        wv.uiDelegate = self
        wv.navigationDelegate = self
        containerView.addSubview(wv)
        containerView.sendSubviewToBack(wv)
        self.webView = wv
        self.isPageLoaded = false

        loadInlineCapturePage()
    }

    private func loadInlineCapturePage() {
        isPageLoaded = false
        webView?.loadHTMLString(
            Self.captureHTML,
            baseURL: URL(string: "https://\(Self.virtualSecureOriginHost)/")
        )
    }

    /// 开始免跳转键盘内语音听写
    public func startDictation(hasFullAccess: Bool) {
        guard isModuleEnabled else {
            onStateChange?(.unavailable(reason: "语音模块已在设置中关闭，请先开启语音开关"))
            return
        }
        guard hasFullAccess else {
            onStateChange?(.unavailable(reason: "请前往「系统设置 → 通用 → 键盘 → ClickType」开启「允许完全访问」以启用麦克风桥接"))
            return
        }
        let micPerm = AVAudioApplication.shared.recordPermission
        guard micPerm == .granted else {
            onStateChange?(.unavailable(reason: "请先打开「ClickType」主应用，点击一键授予麦克风权限"))
            return
        }
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        guard speechStatus == .authorized else {
            onStateChange?(.unavailable(reason: "请先打开「ClickType」主应用，点击一键授予语音识别权限"))
            return
        }
        if speechRecognizer == nil {
            speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            onStateChange?(.unavailable(reason: "系统语音识别服务暂不可用，请检查系统设置→键盘→启用听写"))
            return
        }

        if let container = hostView {
            attachIfNeeded(to: container)
        }
        guard webView != nil else {
            onStateChange?(.unavailable(reason: "采音视图尚未挂载，请重开键盘重试"))
            return
        }

        stopDictationInternal(emitIdle: false)
        isRecording = true
        didFallbackFromOnDevice = false
        lastCommittedTranscript = ""
        onStateChange?(.starting)

        beginSpeechTask(recognizer: recognizer, forceOnDevice: recognizer.supportsOnDeviceRecognition)
        startHeartbeat()

        startupTimeoutTimer?.invalidate()
        startupTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording else { return }
                // 若 4 秒仍停留在 starting（例如 WebContent 进程刚被系统回收），自动重载页面再拉起一次
                if !self.isPageLoaded {
                    self.pendingStartAfterLoad = true
                    self.loadInlineCapturePage()
                }
            }
        }

        if isPageLoaded {
            triggerJSCapture()
        } else {
            pendingStartAfterLoad = true
        }
    }

    private func beginSpeechTask(recognizer: SFSpeechRecognizer, forceOnDevice: Bool) {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()

        let req = SFSpeechAudioBufferRecognitionRequest()
        if forceOnDevice {
            req.requiresOnDeviceRecognition = true
        }
        req.shouldReportPartialResults = true
        if #available(iOS 16.0, *) {
            req.addsPunctuation = true
        }
        self.recognitionRequest = req

        self.recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording else { return }
                if let result {
                    let current = result.bestTranscription.formattedString
                    self.applyIncrementalTranscript(current)
                    self.onFullTranscriptUpdate?(current, result.isFinal)
                    if result.isFinal {
                        self.stopDictation()
                    }
                    return
                }
                if let error {
                    // 若系统报告离线包尚未下载导致强制端侧失败，自动无缝降级至系统默认识别而不中断当前录音流
                    if forceOnDevice && !self.didFallbackFromOnDevice && self.lastCommittedTranscript.isEmpty,
                       let rec = self.speechRecognizer {
                        self.didFallbackFromOnDevice = true
                        self.beginSpeechTask(recognizer: rec, forceOnDevice: false)
                        return
                    }
                    if self.lastCommittedTranscript.isEmpty {
                        let msg = error.localizedDescription
                        self.stopDictationInternal(emitIdle: false)
                        self.onStateChange?(.unavailable(reason: "语音识别结束：\(msg)"))
                    } else {
                        self.stopDictation()
                    }
                }
            }
        }
    }

    private func triggerJSCapture() {
        // 注意末尾 `; 0`：防止 async 函数返回 JS Promise 触发 WKWebView evaluateJavaScript 类型不支持错误
        webView?.evaluateJavaScript("window.__clicktypeStartCapture && window.__clicktypeStartCapture(); 0") { [weak self] _, error in
            if let error {
                Task { @MainActor [weak self] in
                    guard let self, self.isRecording else { return }
                    self.stopDictationInternal(emitIdle: false)
                    self.onStateChange?(.unavailable(reason: "麦克风桥接启动异常：\(error.localizedDescription)"))
                }
            }
        }
    }

    /// 停止听写并立即释放 WebKit 麦克风轨道与 Speech 任务（在 UIInputViewController.viewWillDisappear 中必须调用）
    public func stopDictation() {
        stopDictationInternal(emitIdle: true)
    }

    private func stopDictationInternal(emitIdle: Bool) {
        isRecording = false
        pendingStartAfterLoad = false
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        startupTimeoutTimer?.invalidate()
        startupTimeoutTimer = nil

        webView?.evaluateJavaScript("window.__clicktypeStopCapture && window.__clicktypeStopCapture(); 0", completionHandler: nil)

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        if emitIdle {
            onStateChange?(.idle)
        }
    }

    /// 彻底卸载隐藏 WKWebView 桥接器（用于内存告警或关闭语音插件时）
    public func teardownWebBridge() {
        stopDictationInternal(emitIdle: true)
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
        webView?.removeFromSuperview()
        webView = nil
        isPageLoaded = false
    }

    /// 计算新旧识别结果的最长公共前缀（LCP），优雅支持 `addsPunctuation = true` 自动插入逗号/句号时的回改上屏
    private func applyIncrementalTranscript(_ current: String) {
        guard current != lastCommittedTranscript else { return }

        let oldChars = Array(lastCommittedTranscript)
        let newChars = Array(current)
        let minLen = min(oldChars.count, newChars.count)
        var lcp = 0
        while lcp < minLen && oldChars[lcp] == newChars[lcp] {
            lcp += 1
        }

        let deleteCount = oldChars.count - lcp
        let inserted = String(newChars[lcp...])
        lastCommittedTranscript = current

        if let onTranscriptDiff {
            onTranscriptDiff(deleteCount, inserted)
        } else if deleteCount == 0 && !inserted.isEmpty {
            onPartialDeltaText?(inserted)
        }
    }

    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.webView?.evaluateJavaScript("window.__clicktypePing && window.__clicktypePing(); 0", completionHandler: nil)
            }
        }
    }

    private func handlePCMBase64(_ base64: String, rms: Float) {
        guard isRecording, recognitionRequest != nil else { return }
        startupTimeoutTimer?.invalidate()
        startupTimeoutTimer = nil
        onStateChange?(.listening(rms: rms))
        guard let data = Data(base64Encoded: base64), !data.isEmpty else { return }
        let frameCount = AVAudioFrameCount(data.count / MemoryLayout<Int16>.size)
        guard frameCount > 0,
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: frameCount),
              let channelPtr = pcmBuffer.int16ChannelData?[0] else { return }

        pcmBuffer.frameLength = frameCount
        data.withUnsafeBytes { rawBuf in
            if let src = rawBuf.baseAddress {
                memcpy(channelPtr, src, Int(frameCount) * MemoryLayout<Int16>.size)
            }
        }
        recognitionRequest?.append(pcmBuffer)
    }

    // MARK: - 内联零网络采集脚本（play-and-record 会话激活 + 盒式抗混叠 16kHz Int16 PCM + 0.8s 心跳 / 2.2s 超时自断麦看门狗）
    private static let captureHTML = """
    <!doctype html>
    <html><head><meta charset="utf-8"></head><body><script>
    (() => {
      const post = (payload) => {
        try {
          window.webkit.messageHandlers.\(messageHandlerName).postMessage(payload);
        } catch (_) {}
      };
      let ctx = null, stream = null, source = null, proc = null, silentGain = null, watchdog = null;
      let stopping = false;
      let lastPing = Date.now();
      let prevSessionType = 'auto';

      function toBase64(int16Arr, len) {
        const bytes = new Uint8Array(int16Arr.buffer, 0, len * 2);
        let bin = '';
        const chunk = 0x8000;
        for (let i = 0; i < bytes.length; i += chunk) {
          bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
        }
        return btoa(bin);
      }

      window.__clicktypePing = () => { lastPing = Date.now(); };

      window.__clicktypeStopCapture = () => {
        if (stopping) return;
        stopping = true;
        if (watchdog) { clearInterval(watchdog); watchdog = null; }
        if (proc) { try { proc.onaudioprocess = null; proc.disconnect(); } catch (e) {} proc = null; }
        if (silentGain) { try { silentGain.disconnect(); } catch (e) {} silentGain = null; }
        if (source) { try { source.disconnect(); } catch (e) {} source = null; }
        if (stream) { try { stream.getTracks().forEach(t => t.stop()); } catch (e) {} stream = null; }
        if (ctx) { try { ctx.close().catch(() => {}); } catch (e) {} ctx = null; }
        try {
          if (navigator.audioSession) navigator.audioSession.type = prevSessionType;
        } catch (_) {}
      };

      window.addEventListener('pagehide', () => window.__clicktypeStopCapture());

      window.__clicktypeStartCapture = async () => {
        window.__clicktypeStopCapture();
        stopping = false;
        lastPing = Date.now();
        try {
          const audioSession = navigator.audioSession;
          prevSessionType = (audioSession && audioSession.type) ? audioSession.type : 'auto';
          try {
            if (audioSession) audioSession.type = 'play-and-record';
          } catch (_) {}

          stream = await navigator.mediaDevices.getUserMedia({
            audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 },
            video: false
          });
          if (stopping) {
            stream.getTracks().forEach(t => t.stop());
            stream = null;
            return;
          }
          const track = stream.getAudioTracks()[0];
          if (track) {
            track.onended = () => {
              if (!stopping) {
                window.__clicktypeStopCapture();
                post({ type: 'interrupted', message: '麦克风音频轨道已结束' });
              }
            };
          }

          const AC = window.AudioContext || window.webkitAudioContext;
          ctx = new AC({ latencyHint: 'interactive' });
          if (ctx.state === 'suspended') {
            await ctx.resume();
          }
          source = ctx.createMediaStreamSource(stream);
          proc = ctx.createScriptProcessor(1024, 1, 1);
          silentGain = ctx.createGain();
          silentGain.gain.value = 0;

          const step = ctx.sampleRate / 16000;
          let pos = 0, acc = 0, cnt = 0;

          proc.onaudioprocess = (ev) => {
            if (stopping) return;
            const input = ev.inputBuffer.getChannelData(0);
            const out = new Int16Array(Math.ceil(input.length / step) + 2);
            let written = 0, energy = 0;
            for (let i = 0; i < input.length; i++) {
              const s = input[i];
              energy += s * s;
              acc += s;
              cnt += 1;
              pos += 1;
              if (pos >= step) {
                pos -= step;
                const avg = Math.max(-1, Math.min(1, acc / cnt));
                out[written++] = avg < 0 ? avg * 0x8000 : avg * 0x7FFF;
                acc = 0;
                cnt = 0;
              }
            }
            if (written > 0) {
              const rms = Math.sqrt(energy / input.length);
              post({
                type: 'pcm',
                data: toBase64(out, written),
                rms: rms
              });
            }
          };

          source.connect(proc);
          proc.connect(silentGain);
          silentGain.connect(ctx.destination);

          if (audioSession) {
            audioSession.onstatechange = () => {
              if (!stopping && audioSession.state === 'interrupted') {
                window.__clicktypeStopCapture();
                post({ type: 'interrupted', message: '音频会话被系统打断' });
              }
            };
          }

          lastPing = Date.now();
          watchdog = setInterval(() => {
            if (Date.now() - lastPing > 2200) {
              window.__clicktypeStopCapture();
              post({ type: 'interrupted', message: '心跳超时自动释放麦克风' });
            }
          }, 500);

          post({ type: 'started' });
        } catch (err) {
          window.__clicktypeStopCapture();
          post({
            type: 'error',
            message: (err && err.name ? (err.name + ': ' + err.message) : String(err))
          });
        }
      };

      post({ type: 'ready' });
    })();
    </script></body></html>
    """
}

extension OfflineWebAudioDictationController: WKUIDelegate, WKNavigationDelegate {
    public func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        if origin.host == Self.virtualSecureOriginHost && type == .microphone {
            decisionHandler(.grant)
        } else {
            decisionHandler(.deny)
        }
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // 允许 loadHTMLString 使用的内部 applewebdata / about 源与虚拟安全源 `.invalid`，物理阻断一切真实外网跳转
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = (url.scheme ?? "").lowercased()
        if url.host == Self.virtualSecureOriginHost || scheme == "about" || scheme == "applewebdata" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        markReadyAndStartIfPending()
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isPageLoaded = false
        if isRecording {
            stopDictationInternal(emitIdle: false)
            onStateChange?(.unavailable(reason: "系统回收了后台采音进程，请再次轻点麦克风继续"))
        }
        loadInlineCapturePage()
    }

    fileprivate func markReadyAndStartIfPending() {
        isPageLoaded = true
        if pendingStartAfterLoad && isRecording {
            pendingStartAfterLoad = false
            triggerJSCapture()
        }
    }
}

extension OfflineWebAudioDictationController: WKScriptMessageHandler {
    nonisolated public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any],
              let msgType = body["type"] as? String else { return }
        let b64 = body["data"] as? String
        let rms = (body["rms"] as? NSNumber)?.floatValue ?? 0
        let errText = body["message"] as? String

        Task { @MainActor [weak self] in
            guard let self else { return }
            switch msgType {
            case "ready":
                self.markReadyAndStartIfPending()
            case "started":
                if self.isRecording {
                    self.onStateChange?(.listening(rms: 0.04))
                }
            case "pcm":
                if let b64 {
                    self.handlePCMBase64(b64, rms: rms)
                }
            case "interrupted":
                if self.isRecording {
                    self.stopDictation()
                }
            case "error":
                self.stopDictationInternal(emitIdle: false)
                self.onStateChange?(.unavailable(reason: errText ?? "麦克风采音桥启动失败，请确认已开启允许完全访问与麦克风权限"))
            default:
                break
            }
        }
    }
}

private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

import UIKit
import WebKit
import Speech
import AVFoundation

/// ClickType — 免跳转 100% 纯离线键盘语音转文字模块（Phase 4 终版）
/// 架构原理：
/// 1. 借道 1x1 pt (`alpha = 0.01`) 透明 WKWebView（WebKit 独立外部进程，驻留窗口层级防节流挂起）
///    通过本地虚拟安全源 `https://clicktype-dictation.invalid/` 调用 `getUserMedia` 采集单声道音频并降采样为 16kHz Int16 PCM；
/// 2. 通过 `WKScriptMessageHandler` 分块回传键盘扩展 Swift 层（附带 0.8s 原生心跳与 2.2s 超时自断麦看门狗，键盘收起或异常必断麦）；
/// 3. 直接喂入 `SFSpeechAudioBufferRecognitionRequest`，强制开启 `requiresOnDeviceRecognition = true` 与 `addsPunctuation = true`；
/// 4. 采用最长公共前缀（LCP）增量差分写回 `UITextDocumentProxy`，完美兼容离线自动标点回改，全程 0 字节联网且扩展自身 Dirty RAM 极低。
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
    /// 纯追加回调（向后兼容）
    public var onPartialDeltaText: ((String) -> Void)?
    /// 支持自动标点回改的 LCP 差分回调：(需回删字符数, 新增插入文本)
    public var onTranscriptDiff: ((_ deleteBackwardCount: Int, _ insertText: String) -> Void)?

    private weak var hostView: UIView?
    private var webView: WKWebView?
    private var heartbeatTimer: Timer?
    private var resignObserver: NSObjectProtocol?

    private let speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var lastCommittedTranscript: String = ""
    private var isPageLoaded: Bool = false
    private var pendingStartAfterLoad: Bool = false

    private let pcmFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: true
    )!

    public static let virtualSecureOriginHost = "clicktype-dictation.invalid"
    private static let messageHandlerName = "clicktypeAudioBridge"

    public init(localeIdentifier: String = "zh-CN") {
        self.speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        super.init()

        // 当宿主切换后台或系统挂起键盘时，强制第一时间断麦熄灭系统橙色指示点
        self.resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stopDictation()
            }
        }
    }

    deinit {
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        heartbeatTimer?.invalidate()
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
    }

    /// 挂载 1x1 pt (`alpha = 0.01`) 透明 WKWebView 到键盘主视图（保持在窗口层级且不可 isHidden，避免被 WebKit 节流挂起）
    public func attachIfNeeded(to containerView: UIView) {
        guard isModuleEnabled else { return }
        self.hostView = containerView
        guard webView == nil else {
            if webView?.superview !== containerView {
                containerView.addSubview(webView!)
            }
            return
        }

        let contentController = WKUserContentController()
        contentController.add(WeakScriptHandler(target: self), name: Self.messageHandlerName)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent() // 零磁盘缓存、零 Cookie 留存
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        wv.alpha = 0.01
        wv.isOpaque = false
        wv.isHidden = false
        wv.isUserInteractionEnabled = false
        wv.uiDelegate = self
        wv.navigationDelegate = self
        containerView.addSubview(wv)
        self.webView = wv
        self.isPageLoaded = false

        wv.loadHTMLString(
            Self.captureHTML,
            baseURL: URL(string: "https://\(Self.virtualSecureOriginHost)/")
        )
    }

    /// 开始免跳转纯离线听写（调用前逐级校验模块化开关、hasFullAccess、授权与端侧离线模型就绪态）
    public func startDictation(hasFullAccess: Bool) {
        guard isModuleEnabled else {
            onStateChange?(.unavailable(reason: "离线语音模块已在隐私面板中关闭，打字功能不受任何影响"))
            return
        }
        guard hasFullAccess else {
            onStateChange?(.unavailable(reason: "免跳转离线语音需在系统键盘设置中开启「允许完全访问」（零联网代码，仅用于本地音频桥接）"))
            return
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            onStateChange?(.unavailable(reason: "请先打开「ClickType」主应用完成一次性麦克风与本地语音识别授权"))
            return
        }
        guard AVAudioSession.sharedInstance().recordPermission == .granted else {
            onStateChange?(.unavailable(reason: "请先在「ClickType」主应用中授予麦克风采音权限"))
            return
        }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            onStateChange?(.unavailable(reason: "系统本地语音识别服务暂不可用，请直接使用拼音输入"))
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            onStateChange?(.unavailable(reason: "当前设备尚未下载中文离线听写模型，请前往「系统设置 → 通用 → 键盘」启用听写以缓存离线包"))
            return
        }

        if let container = hostView {
            attachIfNeeded(to: container)
        }

        stopDictation()
        lastCommittedTranscript = ""
        onStateChange?(.starting)

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true   // 硬锁死 100% 本机离线识别，绝不走云端
        req.shouldReportPartialResults = true
        if #available(iOS 16.0, *) {
            req.addsPunctuation = true           // 开启苹果端侧智能标点
        }
        self.recognitionRequest = req

        self.recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let current = result.bestTranscription.formattedString
                    self.applyIncrementalTranscript(current)
                    if result.isFinal {
                        self.stopDictation()
                    }
                }
                if error != nil {
                    self.stopDictation()
                }
            }
        }

        startHeartbeat()
        if isPageLoaded {
            webView?.evaluateJavaScript("window.__clicktypeStartCapture && window.__clicktypeStartCapture();", completionHandler: nil)
        } else {
            pendingStartAfterLoad = true
        }
    }

    /// 停止听写并立即释放 WebKit 麦克风轨道与 Speech 任务（在 UIInputViewController.viewWillDisappear 中必须调用）
    public func stopDictation() {
        pendingStartAfterLoad = false
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil

        webView?.evaluateJavaScript("window.__clicktypeStopCapture && window.__clicktypeStopCapture();", completionHandler: nil)

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        onStateChange?(.idle)
    }

    /// 彻底卸载隐藏 WKWebView 桥接器（用于内存告警或关闭语音插件时）
    public func teardownWebBridge() {
        stopDictation()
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
                self?.webView?.evaluateJavaScript("window.__clicktypePing && window.__clicktypePing();", completionHandler: nil)
            }
        }
    }

    private func handlePCMBase64(_ base64: String, rms: Float) {
        guard recognitionRequest != nil else { return }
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

    // MARK: - 内联零网络采集脚本（16kHz Int16 PCM 降采样 + 0.8s 心跳联动 2.2s 超时自断麦看门狗）
    private static let captureHTML = """
    <!doctype html>
    <html><head><meta charset="utf-8"></head><body><script>
    (() => {
      let ctx = null, stream = null, source = null, proc = null, silentGain = null, watchdog = null;
      let lastPing = Date.now();

      function toBase64(int16Arr) {
        const bytes = new Uint8Array(int16Arr.buffer);
        let bin = '';
        const chunk = 0x8000;
        for (let i = 0; i < bytes.length; i += chunk) {
          bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
        }
        return btoa(bin);
      }

      function downsampleTo16k(float32Buf, inRate) {
        if (inRate === 16000) {
          const out = new Int16Array(float32Buf.length);
          for (let i = 0; i < float32Buf.length; i++) {
            const s = Math.max(-1, Math.min(1, float32Buf[i]));
            out[i] = s < 0 ? s * 0x8000 : s * 0x7FFF;
          }
          return out;
        }
        const ratio = inRate / 16000;
        const outLen = Math.floor(float32Buf.length / ratio);
        const out = new Int16Array(outLen);
        for (let i = 0; i < outLen; i++) {
          const idx = Math.floor(i * ratio);
          const s = Math.max(-1, Math.min(1, float32Buf[idx]));
          out[i] = s < 0 ? s * 0x8000 : s * 0x7FFF;
        }
        return out;
      }

      window.__clicktypePing = () => { lastPing = Date.now(); };

      window.__clicktypeStopCapture = () => {
        if (watchdog) { clearInterval(watchdog); watchdog = null; }
        if (silentGain) { try { silentGain.disconnect(); } catch (e) {} silentGain = null; }
        if (proc) { try { proc.disconnect(); proc.onaudioprocess = null; } catch (e) {} proc = null; }
        if (source) { try { source.disconnect(); } catch (e) {} source = null; }
        if (stream) { stream.getTracks().forEach(t => t.stop()); stream = null; }
        if (ctx) { try { ctx.close(); } catch (e) {} ctx = null; }
      };

      window.__clicktypeStartCapture = async () => {
        window.__clicktypeStopCapture();
        lastPing = Date.now();
        try {
          stream = await navigator.mediaDevices.getUserMedia({
            audio: { echoCancellation: true, noiseSuppression: true, channelCount: 1 },
            video: false
          });
          ctx = new (window.AudioContext || window.webkitAudioContext)();
          if (ctx.state === 'suspended') {
            await ctx.resume();
          }
          source = ctx.createMediaStreamSource(stream);
          proc = ctx.createScriptProcessor(2048, 1, 1);
          silentGain = ctx.createGain();
          silentGain.gain.value = 0;

          proc.onaudioprocess = (ev) => {
            const input = ev.inputBuffer.getChannelData(0);
            let sum = 0;
            for (let i = 0; i < input.length; i++) sum += input[i] * input[i];
            const rms = Math.sqrt(sum / input.length);
            const pcm16 = downsampleTo16k(input, ctx.sampleRate);
            window.webkit.messageHandlers.\(messageHandlerName).postMessage({
              type: 'pcm',
              data: toBase64(pcm16),
              rms: rms
            });
          };
          source.connect(proc);
          proc.connect(silentGain);
          silentGain.connect(ctx.destination);

          // 死锁看门狗：若键盘被系统收起或宿主挂起未调 stop，超过 2.2 秒无心跳自动释放麦克风轨道
          watchdog = setInterval(() => {
            if (Date.now() - lastPing > 2200) window.__clicktypeStopCapture();
          }, 500);
        } catch (err) {
          window.webkit.messageHandlers.\(messageHandlerName).postMessage({
            type: 'error',
            message: String(err)
          });
        }
      };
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
        // 严格仅放行内部虚拟安全源 `clicktype-dictation.invalid` 的麦克风请求，拒绝一切其他源与摄像头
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
        // 物理阻断 WKWebView 一切外部真实网络导航，仅允许虚拟安全源 `.invalid` 内联加载
        if let url = navigationAction.request.url,
           url.host == Self.virtualSecureOriginHost || url.absoluteString == "about:blank" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isPageLoaded = true
        if pendingStartAfterLoad {
            pendingStartAfterLoad = false
            webView.evaluateJavaScript("window.__clicktypeStartCapture && window.__clicktypeStartCapture();", completionHandler: nil)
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
            if msgType == "pcm", let b64 {
                self.handlePCMBase64(b64, rms: rms)
            } else if msgType == "error" {
                self.stopDictation()
                self.onStateChange?(.unavailable(reason: errText ?? "麦克风采音桥启动失败，已回退纯打字模式"))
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

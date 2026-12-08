import Foundation
import Darwin.Mach

public struct ClickTypeCandidate: Identifiable, Equatable {
    public let id: Int
    public let word: String
    public let rawKey: String
    public let consumedKeys: Int
    public let isPrediction: Bool
    public let isEnglish: Bool
}

public struct ClickTypeRuntimeMetrics {
    public let dirtyMemoryMB: Double
    public let mappedDictMB: Double
    public let coldStartMs: Double
    public let learnedEntries: Int
    public let customEntries: Int
}

/// Swift 零拷贝桥接封装：直接驱动 C++17 `PKEngine` (`mmap(PROT_READ)` + 音节 DAG + Viterbi N-best)
@MainActor
public final class ClickTypeEngineBridge: ObservableObject {
    @Published public private(set) var candidates: [ClickTypeCandidate] = []
    @Published public private(set) var segmentedPinyin: String = ""
    @Published public private(set) var rawPinyin: String = ""
    /// 九键左侧栏的音节选项（如 96 -> wo, yo, w, x, y, z）
    @Published public private(set) var t9Options: [String] = []
    @Published public private(set) var isT9: Bool = false

    private var handle: OpaquePointer?

    public init() {
        self.handle = pk_engine_create()
    }

    deinit {
        if let h = handle {
            pk_engine_destroy(h)
        }
    }

    @discardableResult
    public func mountDictionary(pkdictPath: String?, walPath: String?) -> Bool {
        guard let h = handle else { return false }
        var mounted = false
        if let pkdictPath {
            mounted = pkdictPath.withCString { cPath in
                pk_engine_open_mmap(h, cPath, false)
            }
        }
        if let walPath {
            _ = walPath.withCString { cWal in
                pk_engine_open_user_store(h, cWal)
            }
        }
        syncPreferences()
        return mounted
    }

    public func syncPreferences() {
        guard let h = handle else { return }
        let prefs = ClickTypePreferences.shared
        pk_engine_set_shuangpin(h, prefs.shuangpinEnabled)
        pk_engine_set_fuzzy(h, prefs.fuzzyEnabled)
        pk_engine_set_learning_enabled(h, prefs.localLearnEnabled)
        refreshPublishedState()
    }

    /// 切换九键模式；会丢弃未上屏的拼音串
    public func setT9(_ enabled: Bool) {
        guard let h = handle, enabled != isT9 else { return }
        pk_engine_set_t9(h, enabled)
        isT9 = enabled
        refreshPublishedState()
    }

    @discardableResult
    public func selectT9Option(at index: Int) -> Bool {
        guard let h = handle, index >= 0 else { return false }
        let ok = pk_engine_t9_select_option(h, index)
        refreshPublishedState()
        return ok
    }

    /// 未上屏拼音的字母形式：全拼为原始按键，九键为首选解析出的拼音（去掉分隔符）
    public var compositionLiteral: String {
        let source = isT9 ? segmentedPinyin : rawPinyin
        return source.replacingOccurrences(of: "'", with: "")
    }

    public func setContext(_ previousWord: String) {
        guard let h = handle else { return }
        previousWord.withCString { cStr in
            pk_engine_set_context(h, cStr)
        }
        refreshPublishedState()
    }

    public func pushKey(_ key: Character, normX: Float = -1, normY: Float = -1, keyW: Float = 0.1, keyH: Float = 0.333) {
        guard let h = handle, let ascii = key.asciiValue else { return }
        pk_engine_push_key(h, CChar(bitPattern: ascii), normX, normY, keyW, keyH)
        refreshPublishedState()
    }

    @discardableResult
    public func backspace() -> Bool {
        guard let h = handle else { return false }
        let consumed = pk_engine_backspace(h)
        refreshPublishedState()
        return consumed
    }

    public func resetComposition() {
        guard let h = handle else { return }
        pk_engine_reset(h)
        refreshPublishedState()
    }

    /// 选中候选词（原生支持分段部分上屏 Partial Commit：仅消费前缀音节，剩余音节自动留存重算）
    public func selectCandidate(at index: Int) -> String {
        guard let h = handle else { return "" }
        var buf = [CChar](repeating: 0, count: 128)
        _ = pk_engine_select_candidate(h, index, &buf, buf.count)
        let committed = String(cString: buf)
        refreshPublishedState()
        return committed
    }

    public func importTSV(_ tsvText: String) -> Int {
        guard let h = handle else { return 0 }
        let count = tsvText.withCString { cStr in
            pk_engine_import_tsv(h, cStr)
        }
        refreshPublishedState()
        return Int(count)
    }

    public func exportTSV() -> String {
        guard let h = handle else { return "" }
        let needed = pk_engine_export_tsv(h, nil, 0)
        var buf = [CChar](repeating: 0, count: max(64, Int(needed) + 4))
        _ = pk_engine_export_tsv(h, &buf, buf.count)
        return String(cString: buf)
    }

    public func clearUserDictionary() {
        guard let h = handle else { return }
        pk_engine_clear_user_dict(h)
        refreshPublishedState()
    }

    /// 读取当前进程真实 Darwin Jetsam 脏内存水位 (`task_vm_info.phys_footprint`) 与引擎状态
    public func currentMetrics() -> ClickTypeRuntimeMetrics {
        var st = PKEngineStats()
        if let h = handle {
            pk_engine_get_stats(h, &st)
        }
        return ClickTypeRuntimeMetrics(
            dirtyMemoryMB: Self.currentProcessDirtyMemoryMB(),
            mappedDictMB: Double(st.mapped_dict_bytes) / (1024.0 * 1024.0),
            coldStartMs: st.cold_start_ms,
            learnedEntries: Int(st.user_learned_count),
            customEntries: Int(st.user_custom_count)
        )
    }

    public static func currentProcessDirtyMemoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0.0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }

    private func refreshPublishedState() {
        guard let h = handle else { return }
        if let segPtr = pk_engine_segmented_pinyin(h) {
            segmentedPinyin = String(cString: segPtr)
        }
        if let rawPtr = pk_engine_raw_pinyin(h) {
            rawPinyin = String(cString: rawPtr)
        }
        let optionCount = Int(pk_engine_t9_option_count(h))
        var options: [String] = []
        options.reserveCapacity(optionCount)
        for idx in 0..<optionCount {
            if let ptr = pk_engine_t9_option(h, idx) {
                options.append(String(cString: ptr))
            }
        }
        if options != t9Options {
            t9Options = options
        }

        let total = Int(pk_engine_candidate_count(h))
        var nextList: [ClickTypeCandidate] = []
        nextList.reserveCapacity(total)
        for idx in 0..<total {
            var cOut = PKCandidateOut()
            if pk_engine_get_candidate(h, idx, &cOut) {
                let wordStr = withUnsafePointer(to: &cOut.word) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 96) { String(cString: $0) }
                }
                let rkStr = withUnsafePointer(to: &cOut.raw_key) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) }
                }
                nextList.append(
                    ClickTypeCandidate(
                        id: idx,
                        word: wordStr,
                        rawKey: rkStr,
                        consumedKeys: Int(cOut.consumed_keys),
                        isPrediction: cOut.is_prediction != 0,
                        isEnglish: cOut.is_english != 0
                    )
                )
            }
        }
        candidates = nextList
    }
}

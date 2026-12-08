# ClickType — 纯离线极简 iOS 中文输入法（含免跳转端侧离线语音）

以极简视觉骨架（素白 `#F4F4F5` / 墨黑 `#09090B`）与零联网隐私红线为核心构建的全栈纯离线中文输入法工程：

- **0 字节外发联网**：全工程严禁 `URLSession` 外发、第三方统计/遥测 SDK 与云端同步。
- **双模态渐进式权限解耦**：
  - **默认纯净打字态（无需开启完全访问）**：100% 本地 `mmap(PROT_READ)` 四层拼音词库、N-best Viterbi 整句解码、分段部分上屏、Goodman 二维高斯触点容错、小鹤双拼与指数衰减动态调频全部可用。
  - **按需免跳转纯离线语音态**：借道键盘内 `1x1 pt` 虚拟安全源（`https://clicktype-dictation.invalid/`）`WKWebView` 采集 `16kHz Int16 PCM`，喂入强制开启 `requiresOnDeviceRecognition = true` 与 `addsPunctuation = true` 的苹果端侧离线识别器，内置 `0.8s` 心跳与 `2.2s` 超时自断麦看门狗。
- **极致性能与内存水位**：`clicktype.pkdict` 二进制镜像 **约 48 MB**（64B 对齐，`mmap` 只读洁净页），冷启动 `< 1ms`，单次击键解码 `P99 < 3ms`，常驻 Dirty RAM `< 25 MB`（远离 iOS 48 MB Jetsam 红线）。

---

<img src="docs/app-icon.png" width="96" alt="ClickType 图标">

## 键盘主题

键盘内置九套主题，前六套都有浅色与深色两种外观，后三套是浅色系，版式遵循 iOS 系统键盘规范（3pt 边距、6pt 键间距、54pt 行距、SF Symbols 图标、动作型回车使用强调色）：

| 主题 | 风格 | 图标线条 |
| --- | --- | --- |
| **经典** | 贴近系统键盘的灰阶层级与系统蓝强调色 | 常规 |
| **素墨** | 品牌 Zinc 黑白单色，细描边 | 细线 |
| **极光** | 柔和渐变底、半透明键帽、靛紫强调色 | 略粗 |
| **炭** | 深炭灰底 `#111214`，无边框的微背景块键位，哑琥珀强调色 | 常规 |
| **纸** | 暖白底 `#F2F0EB`，键位不填色、只用 0.5pt 细线分隔，灰青强调色 | 细线 |
| **铝** | 铝灰底 `#D4D5D2`，0.5pt 内描边键位，陶橙强调色 | 常规 |
| **浅粉** | 灰粉底 `#DCCFCB`，同色系浅一档的键位，低饱和 | 常规 |
| **浅黄** | 灰黄底 `#DDD6BE`，同色系浅一档的键位，低饱和 | 常规 |
| **浅绿** | 灰绿底 `#CBD5CB`，同色系浅一档的键位，低饱和 | 常规 |

![经典、素墨、极光三套主题预览](docs/theme-preview.png)

- 主应用「主题」页可选择主题与外观（跟随系统 / 浅色 / 深色）。
- 键盘候选栏空闲时，轻点左侧调色盘图标可循环切换主题；未开启完全访问时同样可用（偏好保存在扩展私有沙盒）。
- 九套主题的文字统一用苹方（PingFang SC），包括键位上的字母和数字、拼音串、候选词；表情符号仍用系统表情字体。
- 全部色值、字体与图标线宽集中在 `ios/Shared/ClickTypeTheme.swift`，键盘扩展与主应用预览共用同一份参数。
- 首选候选、强调色回车键上的文字加一档字重；普通换行显示回车箭头图标，发送 / 搜索 / 确定等动作仍显示文字。

> 预览图由主题色值与版式参数渲染生成，只示意配色与版式；字体和图标以真机为准。

---

## 九键

中文输入支持九键（主应用「键盘」页切换，或在键盘里长按「中/英」）。交互参照微信输入法：

- **左侧栏**：输入时列出当前位置可能的拼音（如 `96` → wo、yo、w、x、y、z），整句首选用到的音节排在最前；点选即锁定该音节，退格先撤销锁定。空闲时为常用中文标点。
- **1 键**：输入时为「分词」，空闲时打开符号面板。
- **长按数字键**：直接输入数字。
- **右侧列**：退格、重输（清空拼音串）、表情。
- **底行**：符号、123（九宫格数字键盘）、空格、中/英、回车（输入中显示「确定」，上屏拼音字母）。
- **联想**：上屏后候选栏给出联想词，右侧 × 可关闭。
- **数字类输入框**（电话、验证码等）自动弹出九宫格数字键盘。

引擎侧，数字键在词库 Trie 上并行展开为 3~4 个字母，复用全拼的整句 Viterbi 解码、分段上屏、上下文联想与用户调频（九键与全键盘共享同一份学习数据）。输入以声母结尾时（如 `9` 或 `w`）自动补出最常用的单字。

![九键预览](docs/t9-preview.png)

---

## 语言模型与准确率

词频和词语搭配概率从约 1.27 亿字的公开语料统计得到（27 万词、200 万条二元搭配，Witten-Bell 平滑），
解码按 `ln P(词 | 前词)` 打分。精确拼写优先于邻键纠错；模糊音默认关闭，可在 App 的隐私面板里打开。
在 6000 句不参与训练的真实语句上，全键盘整句首选命中率 60–76%，九键 42–64%。
训练流程、语料来源和评测方法见 [tools/lm_builder/README.md](tools/lm_builder/README.md)。

## 目录结构

```text
.
├── ClickType_纯离线输入法原型.html       # Phase 1：完整单文件高还原交互与算法原型
├── tools/dict_builder/                   # Phase 2：离线词库清洗与 64B 对齐 .pkdict 二进制编译器
│   ├── pkdict_format.py                  # PKDC 二进制头、CRC32 与 8-bit 量化规范
│   ├── prepare_corpus.py                 # 8,105 规范字 + 雾凇拼音候选词 + 2万英文（候选词表）
│   ├── build_pkdict.py                   # 空闲双向链表双数组 Trie 与二进制镜像构建器
│   ├── verify_pkdict.py                  # mmap 零拷贝完整性、0 孤立节点与 8,105 字覆盖校验
│   └── data/tghz2013_8105.txt            # 《通用规范汉字表》8,105 字权威基准表
├── engine/                               # Phase 3：跨平台 C++17 零拷贝核心解码引擎 + C ABI
│   ├── include/purekey_engine.h          # 供 Swift / Rust / WASM 调用的纯 C ABI 头文件
│   ├── src/mmap_dict.{hpp,cpp}           # POSIX mmap(PROT_READ) 双数组 Trie 与量化 Bigram 二分检索
│   ├── src/spelling_algebra.{hpp,cpp}    # 二维高斯触点似然、模糊音与小鹤双拼零膨胀映射
│   ├── src/viterbi_decoder.{hpp,cpp}     # 全音节 DAG、N-best Viterbi (beam=8)、部分上屏与平行英文
│   ├── src/user_learning.{hpp,cpp}       # 沙盒 WAL 追加日志与指数时间衰减调频 + TSV 快照
│   └── tests/{test_engine,bench_engine}.cpp
├── ios/                                  # Phase 4 & Phase 5：iOS 原生宿主与系统键盘扩展工程
│   ├── ClickType.xcodeproj               # 可直接在 Xcode 打开编译的原生工程 (app.clicktype.offline)
│   ├── project.yml                       # XcodeGen 规范配置
│   ├── Shared/                           # Swift <-> C ABI 桥接、Mach phys_footprint 监控与双模态偏好
│   ├── ClickTypeKeyboard/                # UIInputViewController + OfflineWebAudioDictation 免跳转离线语音
│   └── ClickTypeApp/                     # SwiftUI 试打沙盒、瑞士网格隐私面板、一次性语音授权引导与 TSV 管理
└── tests/
    ├── test_phase1_prototype.py          # Playwright 浏览器端到端验收测试
    └── test_ios_and_voice_audit.py       # 零联网代码静态审计、Plist/Entitlements 与 C ABI 符号一致性校验
```

---

## 快速构建与全链路验收

```bash
# 0. 用仓库自带的语言模型数据生成词库 build/clicktype.pkdict（Xcode 工程引用这个文件）
tools/build_dict.sh

# 1. 编译 C++17 零拷贝解码引擎并运行回归与性能基准测试
cmake -S engine -B build/engine
cmake --build build/engine -j4
./build/engine/test_engine build/clicktype.pkdict
./build/engine/bench_engine build/clicktype.pkdict

# 2. 校验 64 字节对齐离线词库镜像 clicktype.pkdict
python3 tools/dict_builder/verify_pkdict.py \
  --pkdict build/clicktype.pkdict \
  --tghz tools/dict_builder/data/tghz2013_8105.txt

# 3. 运行 HTML 原型端到端交互测试与 iOS 零联网安全审计
python3 tests/test_phase1_prototype.py
python3 tests/test_ios_and_voice_audit.py
```

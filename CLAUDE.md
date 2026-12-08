# ClickType 项目约定

- 用中文回复。
- 候选词不做任何过滤（包括不雅词）。

## 设计规范

所有界面、图标、字体、配色方面的工作，动手前先用项目内的 `apple-hig` 技能
（`.claude/skills/apple-hig/`，苹果人机界面指南，来源 justinwetch/HIGAgentSkills）
查对应条目，并按它执行。常用入口：

- 应用图标：`references/hig/app-icons.md`
- 键盘：`references/hig/virtual-keyboards.md`、`keyboards.md`
- 字体、颜色、深色模式、图标：`typography.md`、`color.md`、`dark-mode.md`、`icons.md`、`sf-symbols.md`

做应用图标时已经踩过的坑（都是规范明确反对的）：

- 不用纯描边形状，用实心填充形状；层次靠形状叠加和不透明度。
- 不自己画投影、高光、发光、立体厚度，这些交给系统。
- 不复刻界面元素（比如画一个键帽）。
- 只表达一个核心概念，形状尽量少，纯色或渐变底，不必填满画布。
- 提供不带圆角的方形满版图，由系统裁切；PNG 不带透明通道。

审美上用户的要求很高：宁可先出几个方向让用户挑，也不要直接定稿一个。

## 构建与验证

- 这里是 Linux 容器，没有 Swift/Xcode。Swift 改动只能做语法检查，必须如实说明未编译。
- 词库：`tools/build_dict.sh` 生成 `build/clicktype.pkdict`。
- 引擎：`cmake -S engine -B build/engine && cmake --build build/engine`，
  然后 `./build/engine/test_engine build/clicktype.pkdict`。
- 改了解码或语言模型后，用 `eval_accuracy` 复测准确率（见 `tools/lm_builder/README.md`）。

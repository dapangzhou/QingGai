# 参与轻改

改写规则以通用对话为目标。修复语义问题时，请给出一条可公开的虚构草稿，标注必须保留的限制，并补一条容易误判的相反例子。例如「能不能换」和「已经决定换」应有不同的检查结果。

## 从干净目录开始

在 Apple 芯片 Mac 上安装包含 Swift 和 macOS SDK 的开发工具。构建脚本使用 Swift 5 语言模式，目标为 arm64、macOS 14。项目没有第三方 Swift 包依赖。

```bash
bash build.sh
bash test.sh core
bash test.sh ui
bash test.sh lab
```

`bash test.sh` 依次运行以上全部检查。界面测试需要已登录的 macOS 图形会话，无需启动 ChatGPT。构建默认使用本机临时签名。需要稳定的个人签名时，可在自己的环境中指定 `QINGGAI_SIGN_ID`。构建脚本接受一个应用输出路径，若已有同名文件会停止。

| 模块 | 位置 |
| --- | --- |
| 应用生命周期、请求和回填 | [App](Sources/App.swift)、[Composer](Sources/Composer.swift) |
| 读取当前聊天、过滤和选择上文 | [Transcript](Sources/Transcript.swift)、[Context](Sources/Context.swift) |
| 任务判断、构造请求、检查改写 | [Policy](Sources/Policy.swift)、[Engine](Sources/Engine.swift)、[Audit](Sources/Audit.swift) |
| 服务配置、钥匙串与请求协议 | [Services](Sources/Services.swift)、[ServiceSettings](Sources/ServiceSettings.swift)、[ModelAPI](Sources/ModelAPI.swift) |
| 星光、动效与位置 | [Panel](Sources/Panel.swift)、[Mist](Sources/Mist.swift)、[Placement](Sources/Placement.swift)、[Ribbon](Sources/Ribbon.swift) |
| 单次选项、设置与原文对比 | [ControlDeck](Sources/ControlDeck.swift)、[DeckView](Sources/DeckView.swift)、[Preferences](Sources/Preferences.swift)、[Comparison](Sources/Comparison.swift) |
| 独立动效样机 | [动画实验室](动画实验室/使用说明.md) |

## 选择测试

```bash
bash test.sh semantic      # 语义保留和原文隔离
bash test.sh replay        # 分别回放 3.6 和 4.0 各 12 组固定改写
python3 Tests/RetryEntryChecks.py  # 24 组入口与正文及 10 组重试时效，无网络
bash Tests/loopback.sh     # 仅在本机检查 HTTP、复核、重试范围、工作台确认与异常处理
bash test.sh interaction   # 悬停、拖动和模拟输入框
bash test.sh deck          # 单次设置和上文选择
bash test.sh sheet         # 可选，需要 Mac 图形会话，离屏测试 7 条弹窗操作
```

- `core` 还包括 `check`、`quality` 和 `focus`。`ui` 还包括 `mist`、`placement`、`views`。原有 `Tests/*.sh` 是相应分组的便捷入口。
- 测试构建定义 `QINGGAI_TEST`，关闭主程序入口和真实改写请求。固定样例在 `Tests/*.json`。新检查见 [AnswerBoundaryChecks](Tests/AnswerBoundaryChecks.swift)，包含身份、计价口径、留空与提示适用范围的正反例。请勿用日常聊天替换测试样本。
- 默认清理临时文件。如需保留演示图，使用 `QINGGAI_TEST_OUTPUT="$PWD/shots" bash test.sh ui`，输出目录须尚未创建。发布前逐张检查，避免带入设置或真实消息。
- GitHub 的 macOS 检查构建主应用、验证签名、运行核心离线测试并构建动画实验室。修改交互时请另外在本机运行 `bash test.sh ui`。

## 复现 Build 27 的本机对照

从公开仓库可以直接运行 `bash test.sh replay` 回放固定样本，或用 `bash Tests/performance.sh` 测量当前版本。

以下跨版本对照仅供持有 Build 26 源码快照和对应虚构样本归档的维护者使用。这两份材料不随仓库或安装包分发。4.0.3 标签无法替代 Build 26。

```bash
bash Tests/replay-candidates.sh "$BUILD26" "$ARCHIVE26" > replay.json
bash Tests/performance.sh "$BUILD26"
```

- 重放脚本核对归档和基线核心文件的 SHA-256。缺任一复核回包的项目不进入最终文字比较。这里只重放本机流程。两份另行请求的补测不属于历史重放。
- 搜索基准在项目根目录单独运行，使用测试构建和内存虚构记录。后续查询与每次重新处理相同记录的做法对照，两组期望命中顺序必须一致。耗时不作为通过条件。

```bash
(
  set -eu
  tempdir="$(mktemp -d)"
  trap 'rm -rf "$tempdir"' EXIT
  swiftc -swift-version 5 -D QINGGAI_TEST -parse-as-library -whole-module-optimization -O Sources/*.swift Tests/SearchBenchmark.swift -o "$tempdir/search"
  for run in 1 2 3 4 5; do "$tempdir/search"; done
)
```

- [本轮记录](docs/v4/Build27.md)说明了用例范围、计数、性能与尚未验证的真实操作。应用启动、回环和实际回答需分开评价。

## 提交前

1. 保持修改范围集中，说明改动前后的行为、已运行的测试和仍然存在的限制。
2. 使用项目中的 `.swift-format` 整理修改过的 Swift 文件。可运行 `xcrun swift-format format --in-place 文件名.swift`。
3. 检查 `git diff --cached --check` 和 `git diff --cached --stat`。仓库按目录限定可跟踪文件，如需新增类型先检查 `.gitignore`。不要强制提交本机配置、联网实验记录、密钥、签名材料、应用包或个人截图。
4. 涉及安全或隐私的问题请优先查看 [安全反馈说明](SECURITY.md)。

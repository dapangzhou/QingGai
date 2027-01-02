# 参与轻改

改写规则以通用对话为目标。修复语义问题时，请给出一条可公开的虚构草稿，标注必须保留的限制，并补一条容易误判的相反例子。例如「能不能换」和「已经决定换」应有不同的检查结果。

## 从干净目录开始

以下说明对应 4.0.6 Build 29。在 Apple 芯片 Mac 上安装包含 Swift 和 macOS SDK 的开发工具。构建脚本使用 Swift 5 语言模式，目标为 arm64、macOS 14。项目没有第三方 Swift 包依赖。聊天入口回放和本机 HTTP 检查还需要 Python 3。

```bash
bash build.sh
bash test.sh core
bash test.sh ui
bash test.sh lab
```

`bash test.sh` 依次运行 `core`、`ui` 和 `lab`。聊天入口回放、工作台窗口操作和本机 HTTP 检查需单独运行。界面测试需要已登录的 macOS 图形会话，无需启动 ChatGPT 或 Codex。构建默认使用本机临时签名。需要稳定的个人签名时，可在自己的环境中指定 `QINGGAI_SIGN_ID`。构建脚本接受一个应用输出路径，若已有同名文件会停止。

| 模块 | 位置 |
| --- | --- |
| 聊天入口、会话核对、写入与撤销 | [App](Sources/App.swift)、[ThreadStamp](Sources/ThreadStamp.swift)、[WriteGuard](Sources/WriteGuard.swift) |
| 两端共用的 SelectionGuard、原生写入和剪贴板 | [Composer](Sources/Composer.swift) |
| 工作台、选区回填、系统服务 | [Studio](Sources/Studio.swift)、[Star](Sources/Star.swift)、[SelectionService](Sources/SelectionService.swift) |
| 发送范围、接收模型和确认条件 | [Delivery](Sources/V4Core.swift)、[Disclosure](Sources/Studio.swift) |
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
python3 Tests/RetryEntryChecks.py  # 73 组入口与请求正文、13 组重试时效及失效反馈
bash Tests/loopback.sh     # 仅在本机检查 HTTP、复核、重试范围、工作台确认与异常处理
bash test.sh interaction   # 悬停、拖动和模拟输入框
bash test.sh deck          # 写入、目标会话、独立剪贴板、单次设置和上文选择
bash test.sh views         # 工作台编辑、确认、缓存、记录与布局
bash test.sh sheet         # 19 个离屏窗口操作场景，含 7 个预览弹窗和 12 个工作台操作
```

- `core` 还包括 `check`、`quality` 和 `focus`。`ui` 还包括 `mist` 和 `placement`。分组见 [test.sh](test.sh)。
- `test.sh` 与聊天入口回放定义 `QINGGAI_TEST`，关闭主程序入口和真实改写请求。固定样例在 `Tests/*.json`。请用虚构材料。身份、计价口径、留空等见 [AnswerBoundaryChecks](Tests/AnswerBoundaryChecks.swift)。数值、单位、专名和禁令的正反例见 [HardConditionChecks](Tests/HardConditionChecks.swift)。初稿与复核冲突、复核失败和保留原稿的处理见 [FinalDecisionChecks](Tests/FinalDecisionChecks.swift)。
- [聊天入口回放](Tests/RetryEntryChecks.py) 从 App、Composer 和 Studio 截取实际入口逻辑，使用模拟输入框和固定回包，在真正写入前截停。移动 `SelectionGuard` 或调整函数边界时，请同步核对截取位置。[本机 HTTP 检查](Tests/loopback.sh) 使用 `QINGGAI_LOOPBACK` 和临时回环服务，不连接外部模型。
- 默认清理临时文件。如需保留演示图，使用 `QINGGAI_TEST_OUTPUT="$PWD/shots" bash test.sh ui`，输出目录须尚未创建。发布前逐张检查，避免带入设置或真实消息。
- [GitHub 的 macOS 检查](.github/workflows/ci.yml) 构建主应用、验证签名，运行 `core`、`deck` 和 `python3 Tests/RetryEntryChecks.py`，并构建动画实验室。修改工作台时请在本机另跑 `views` 和 `sheet`。修改发送流程时请另跑 `bash Tests/loopback.sh`。

## 回填改动如何验收

| 检查点 | 预期行为 |
| --- | --- |
| 默认优化和确认 | 已确认接收模型且没有新增确认条件时，聊天与工作台默认原处替换，不新增截图、访谈或结果确认。按 [Disclosure](Sources/Studio.swift) 核对首次使用一组模型、隐私增强、发送前预览、附加项目资料和重试时接收方或附加内容变化的确认条件。 |
| 选区 | 用旁文、选区、上文、项目说明各不相同的标记检查首轮和复核正文。只提交选中正文，复核可附初稿。本机需检查整稿中的敏感词、疑似凭据和嵌入对象，以及跨选区的项目保护词。覆盖全选、重复片段、组合字符、换行和拼合后超过 16,000 个 UTF-16 代码单元的情况。 |
| 写入和撤销 | [WriteChecks](Tests/WriteChecks.swift) 用离屏文本框、模拟按键和独立剪贴板检查写入。兼容粘贴选区时只粘贴替换片段，不能转为全选。整稿回填和撤销可能借用剪贴板写入整稿。隐私优先时不借用，命中保护规则时停止兼容粘贴。连续两次优化后只撤销最近一次。 |
| 工作台 | [WorkbenchChecks](Tests/WorkbenchChecks.swift) 和 [SheetChecks](Tests/SheetChecks.swift) 检查按钮、星光、⌘↩、焦点与选区变化、原稿保护及撤销。工作台本地回填不借用剪贴板。系统服务的复制返回由用户自行粘贴。 |

离屏测试模拟了部分焦点、辅助功能和模型回包。记录结果时，请将这些测试与真实 ChatGPT 或 Codex 的窗口切换、选区写入和撤销分开。真实宿主验收请用专用空白草稿与虚构内容，无需发送消息。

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

- [Build 27 历史记录](docs/v4/Build27.md)说明了当时的用例范围、计数、性能与尚未验证的真实操作。应用启动、回环和实际回答需分开评价。

## 提交前

1. 保持修改范围集中，说明改动前后的行为、已运行的测试和仍然存在的限制。
2. 使用项目中的 `.swift-format` 整理修改过的 Swift 文件。可运行 `xcrun swift-format format --in-place 文件名.swift`。
3. 检查 `git diff --cached --check` 和 `git diff --cached --stat`。仓库按目录限定可跟踪文件，如需新增类型先检查 `.gitignore`。不要强制提交本机配置、联网实验记录、密钥、签名材料、应用包或个人截图。
4. 涉及安全或隐私的问题请优先查看 [安全反馈说明](SECURITY.md)。

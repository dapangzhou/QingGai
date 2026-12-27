# 轻改 · QingGai

在 Mac 版 ChatGPT 的普通聊天输入框里，点一下星光，改好草稿再发送。轻改会尝试保留你的原意、语气和限制条件。已经说清楚的内容可以原样保留。

**[下载轻改 3.6.1 安装包（DMG）](https://github.com/dapangzhou/QingGai/releases/download/v3.6.1/QingGai-3.6.1-arm64.dmg)** · [安装步骤和校验值](https://github.com/dapangzhou/QingGai/releases/tag/v3.6.1)

Apple 芯片 Mac，构建目标 macOS 14 及以上。打开 DMG，将轻改拖入「应用程序」，推出磁盘映像后启动。无需编译。本版使用临时签名，未经 Apple 公证，首次打开可能被系统拦截。请先核对来源，参阅 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。

[English](docs/english.md) · [完整使用说明](使用说明.md) · [语义评估](docs/evaluation.md) · [参与开发](CONTRIBUTING.md) · [MIT](LICENSE)

<p align="center">
  <img src="docs/images/toolbar.png" width="620" alt="鼠标悬停在紫色星光上，展开仅草稿、上文和优化工具栏">
</p>

> **需要自己的 OpenCode Go 密钥。** 优化使用 DeepSeek V4.1 Flash，按你的 OpenCode Go 账户计量。预览上文在本机完成。点击优化时，草稿、选中的上文和适用的表达偏好会发给 OpenCode Go。轻改不会自动发送 ChatGPT 消息。

## 它会怎么改

假设你正在挑住宿，原话是「民宿酒店对比一下，安静比离市中心近重要，不用帮我选，也不用表格」。

> 比较住民宿和酒店：安静比离市中心近更重要。别替我选，也不用表格。

这是一种可能的改写。数字、否定条件或指代出现疑点时，轻改会提示你对照原稿。检查仍可能漏掉错误。重要内容可以开启「回填前先对比」。

<table>
<tr><td width="38%" align="center">
<img src="docs/images/panel.png" width="285" alt="右键设置面板，选择优化模式、上下文和回填前对比">
</td><td valign="top">

### 一次优化，三项选择

**改多少**　选极速、智能或深度。前两种最多请求一次，深度可追加一次复核。

**参考什么**　默认对追问筛选上文。可以只改草稿，或预览后排除特定轮次。

**怎样回填**　保留自动回填，或每次先比较改动。橙色表示需要核对，绿色箭头可以还原。

<img src="docs/images/running.png" width="480" alt="本机演示中的正在优化状态、历史轮数、耗时和取消按钮">

</td></tr>
</table>

以上图片均来自内置演示和离线界面测试，文字为虚构示例。

## 从源码安装

面向 **Apple 芯片 Mac**，构建目标为 macOS 14 或更高版本。需要含 macOS SDK 的 Xcode 或命令行工具、Git 和 ChatGPT 桌面应用。界面为简体中文。桌面应用的版本和界面结构会影响输入框识别。

在「终端」执行以下命令。脚本会生成本机签名的应用，不会覆盖同名文件。

```bash
git clone https://github.com/dapangzhou/QingGai.git
cd QingGai
bash build.sh "$HOME/Applications/轻改.app" && open "$HOME/Applications/轻改.app"
```

1. 在菜单栏找到魔法棒，打开「轻改设置 → 常规设置」，按系统提示允许轻改控制 ChatGPT。系统支持分应用授权时，只选 ChatGPT。
2. 打开「模型服务 → 管理钥匙串密钥」，填入自己的 [OpenCode Go](https://opencode.ai/go) 密钥，或主动选择从本机 OpenCode 导入。密钥副本保存在 macOS 钥匙串中。
3. 点回普通聊天输入框，输入「帮我比较跑步和游泳，两句话，别替我选」。点紫色星光，核对改写后再自行发送。

还没有密钥也能试用。「轻改设置 → 外观与动画」里提供本机模拟输入框。构建或运行离线测试均不需要密钥。

<details>
<summary>更新、授权和卸载</summary>

- 更新前先从菜单栏退出轻改，备份旧应用并将它移出安装路径。进入仓库，运行 `git pull --ff-only`，再运行上面的构建和打开命令。
- 更换签名或本机重新构建后，macOS 可能要求你再次确认控制权限和钥匙串访问。请核对应用和权限范围。
- 未显示星光时，先检查暂停或隐藏按钮设置，再检查系统权限和输入框焦点。新版系统的权限入口可能显示为「系统与 App 保护覆盖」，其他版本可查看「辅助功能」。
- 卸载前可先在模型服务中移除轻改保存的密钥副本，关闭「登录时打开」，退出后移除应用并撤销权限。移除副本不会撤销服务商处的密钥。

</details>

## 快捷操作

| 操作 | 效果 |
| --- | --- |
| 单击星光或 `⌃⌥P` | 优化。等候模型时再次按快捷键可取消 |
| `Option` + 单击 | 本机预览上文 |
| `Shift` + 单击 | 仅改当前草稿，仍会应用已启用的表达偏好 |
| 右键 / 拖动 | 调整本次选项 / 移动星光并记住位置 |
| `⌃⌥D` / `⌃⌥Z` | 查看差异 / 还原上一步 |

## 隐私边界

- 默认在追问时从当前已加载的最近 20 轮中筛选至多 5 轮。手动选取、只用草稿或关闭上文均可。深度复核还会发送第一版改写。
- 本机检查会尝试拦截凭据和自定义敏感词，可能漏检。草稿里的普通联系方式不会自动打码。请在优化前主动移除机密信息。
- 回填会临时使用系统剪贴板并尝试恢复。剪贴板管理软件可能保留记录。发送到服务商的请求即使取消也可能计入用量。

详见 [数据处理和安全反馈](SECURITY.md)。轻改是独立的第三方工具，与 OpenAI、OpenCode 和 DeepSeek 没有官方隶属关系。

## 开发与验证

```bash
bash build.sh        # 构建到 build/轻改.app
bash test.sh core    # 意图、限制、上下文、固定样本回放
bash test.sh         # 全部离线检查，含界面和独立动画实验室
```

主程序采用 Swift、AppKit 和 SwiftUI。参见 [代码地图和测试说明](CONTRIBUTING.md)、[动画实验室](动画实验室/使用说明.md) 和 [版本记录](CHANGELOG.md)。[12 组语义评估](docs/evaluation.md) 列出了成功和退步的样例，仅评估提示词改写。

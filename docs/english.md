# QingGai · 轻改

[中文](../README.md) · [License](../LICENSE) · [Security](../SECURITY.md)

QingGai is a native Swift menu bar app for the ChatGPT desktop composer on Apple silicon Macs. It rewrites a draft in place, lets you compare changes and undo a rewrite, and leaves sending to you. The interface is in Simplified Chinese.

![The floating toolbar in dark mode](images/toolbar.png)

## Download QingGai 3.7.0

[Download the Apple silicon DMG](https://github.com/dapangzhou/QingGai/releases/download/v3.7.0/QingGai-3.7.0-arm64.dmg) · [Release notes and SHA-256](https://github.com/dapangzhou/QingGai/releases/tag/v3.7.0)

Drag QingGai into Applications, eject the disk image and open the app from Applications. The build targets macOS 14 or later and uses ad hoc signing. It has no Apple notarization. macOS may block launch. Verify the source and review [Apple’s guidance](https://support.apple.com/en-us/102445) before proceeding. Version 3.7.0 includes 30 presets and three custom API options. Existing OpenCode Go profiles remain available. Follow steps 1–3 below to get started.

## Build and launch

Use a Mac with Apple silicon, macOS 14 or later, Git, Xcode or Command Line Tools with a macOS SDK, and the ChatGPT desktop app. The deployment target is macOS 14. Compatibility depends on the desktop app’s accessibility tree.

```bash
git clone https://github.com/dapangzhou/QingGai.git
cd QingGai
bash build.sh "$HOME/Applications/轻改.app" && open "$HOME/Applications/轻改.app"
```

The build uses ad hoc signing by default and refuses to overwrite an existing app. After a rebuild macOS may ask for access again.

1. Click the wand in the menu bar. Open **轻改设置 → 常规设置** and grant access to ChatGPT when prompted. Limit access to ChatGPT if macOS offers per-app permissions.
2. In **模型服务 → 添加服务**, choose a provider, check the model ID, enter your API key and click **保存并启用**. Each profile uses its own Keychain entry. The optional **测试连接** sends a short, potentially billable Ping request. Switch profiles from the menu bar. You can try the built-in demo under **外观与动画** without credentials.
3. Focus a regular ChatGPT conversation. Type a draft and click the floating star or press **Control–Option–P**. Right-click to change the mode and turn on comparison before insertion. Use **Control–Option–D** to compare or **Control–Option–Z** to undo.

## What leaves your Mac

Option-click previews the selected context locally. Shift-click skips conversation history. A rewrite sends the processed draft, any selected context and applicable writing preferences to the selected API endpoint. Deep mode may send the first rewrite for a second pass. These calls use your selected provider account. Automatic filters can miss sensitive content. Insertion temporarily uses the system clipboard.

Run `bash test.sh core` for offline checks, or `bash test.sh` for the full suite including graphical checks. No model key is needed for tests. The [evaluation](evaluation.md) describes a small set of synthetic cases and includes regressions.

This is an independent project with no official affiliation with OpenAI, OpenCode or DeepSeek.

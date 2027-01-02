# QingGai · 轻改

[中文](../README.md) · [License](../LICENSE) · [Security](../SECURITY.md)

QingGai is a native Swift menu bar app for the ChatGPT and Codex desktop composers on Apple silicon Macs. It rewrites a draft in place, lets you compare changes and undo a rewrite, and leaves sending to you. The interface is in Simplified Chinese.

![The default toolbar with Optimize, Interview and Context](v4/星光胶囊.png)

## New in [4.0.4 Build 27](v4/Build27.md)

Press ⌘↩ in the workbench to keep your draft while you review a rewrite. The star can fill the draft after checks. When returning to a chat selection, verify the destination and paste manually with ⌘V within 60 seconds of copying. You can inspect the recipient, masked text and selected context before sending. Search records within the current project, adopt a reviewed result, revert a single change or undo that step. Earlier results retain their own comparison text and review notes.

QingGai rechecks the selected context, preferences, project rules, budget and recipients before sending a request or starting a review. Retries keep confirmed clarifications. It also checks for changes to unconfirmed roles, stated pricing terms and fields that must stay blank. The [Build 26 comparisons](v4/Build26.md) showed mixed results for downstream answers. Review important changes yourself.

## Download QingGai 4.0.4

[Download the Apple silicon DMG](https://github.com/dapangzhou/QingGai/releases/download/v4.0.4/QingGai-4.0.4-arm64.dmg) · [Release notes and SHA-256](https://github.com/dapangzhou/QingGai/releases/tag/v4.0.4)

Drag QingGai into Applications, eject the disk image and open the app from Applications. The build targets macOS 14 or later and uses ad hoc signing. It has no Apple notarization. macOS may block launch. Verify the source and review [Apple’s guidance](https://support.apple.com/en-us/102445) before proceeding. Version 4.0.4 includes 30 presets and three custom API options. Existing OpenCode Go profiles remain available. Follow steps 1–3 below to get started.

## Earlier improvements in 4.0.3

QingGai handles long streams faster and checks privacy and request limits again after preview. Redaction now covers overlapping contact fields. Unexpected tool calls, ambiguous replies and oversized responses leave the draft intact. In a local test with 4,000 chunks, median receive and decode time fell from 482 ms to 39 ms. This test excludes cloud inference. See the [Build 24 results](v4/Build24.md).

## Using QingGai

In a supported existing ChatGPT or Codex conversation, click the star once and keep the original draft focused. QingGai checks that the editor and conversation still match before inserting the rewrite. Switching away and back invalidates the pending write. Press ⌃⌥Z to undo. See the [Build 22 test results](v4/Build22.md) for coverage and limitations.

Choose **打开工作台** in the menu bar for a standalone editor, guided questions and change comparison. To import a selection without accessibility access, use **ChatGPT → Services → 轻改 · 打开选区**. Verify the selection and press ⌘V when you return to the chat.

In both new and existing chats, the floating star may temporarily use the clipboard and restore its previous contents when possible. Check the result before sending. Changes to focus, selection or conversation can stop insertion. Candidate builds use separate settings, storage and Keychain entries. Quit them before using the stable app.

## If the star disappears in Codex

Version 4.0.4 reconnects when Codex briefly exposes only its window during startup or a reload. The star stays at its saved position or appears near the lower-right corner. If the star is waiting for the editor, wait for automatic recovery or click the star to retry. While waiting, QingGai does not read your draft, contact a model or paste text. Once the editor is available, click the star to focus it. Click again with a draft in the editor to start a rewrite.

When upgrading, quit QingGai and back up the previous app before replacing it. You can keep your existing model profiles. macOS may ask you to confirm accessibility and Keychain access again.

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

Option-click previews context locally. Smart selection normally reads the last 20 loaded turns. For some follow-ups, it can read up to 60 loaded turns locally. It expands the search only if the nearest 20 have no match and includes at most five selected turns. Fixed limits are 1, 3, 5 or 10. The panel’s **仅草稿** excludes history but may still include preferences and matched project notes. Shift-click, the toolbar’s **仅草稿** and isolation exclude all three. Isolation still permits a cloud provider. A rewrite sends the processed draft, any selected context and applicable writing preferences to the selected API endpoint. Smart and Deep modes may send the first rewrite for a second pass. These calls use your selected provider account. Automatic filters can miss sensitive content. Insertion temporarily uses the system clipboard.

Run `bash test.sh core` for offline checks, or `bash test.sh` for the full suite including graphical checks. No model key is needed for tests. The [3.6 evaluation](evaluation.md) examines rewrites. The [4.0 trial](v4/真实对照.md) also evaluates answers. Replaying fixed rewrites offline does not measure new answers.

This is an independent project with no official affiliation with OpenAI, OpenCode or DeepSeek.

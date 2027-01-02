# QingGai · 轻改

[中文](../README.md) · [License](../LICENSE) · [Security](../SECURITY.md)

QingGai is a native Swift menu bar app for the ChatGPT and Codex desktop composers on Apple silicon Macs. It rewrites a draft in place, lets you compare changes and undo a rewrite, and leaves sending to you. The interface is in Simplified Chinese.

![The default toolbar with Optimize, Interview and Context](v4/星光胶囊.png)

## [QingGai 4.0.6 Build 29](v4/Build29.md)

- In chat, click the star or press **⌃⌥P**. On the workbench’s **优化草稿** page, click the star, choose **优化草稿** or press **⌘↩**. The rewrite replaces the draft in place. You can edit it before sending. Routine rewrites require no screenshot, interview or comparison step.
- A selection, including Select All, excludes surrounding text, history, preferences, project notes, interview answers and adjustment instructions. After a chat rewrite, **用原稿重试** is unavailable for that selection. Reselect the passage to edit it again.
- Undo with the green arrow for 8 seconds after chat insertion, or press **⌃⌥Z**. Choose **撤销** in the workbench. Each keeps one undo for up to 10 minutes while the draft and target match. Compare with **⌃⌥D** in chat or **更多 → 查看改动** in the workbench.
- First use of a model combination, extra project notes, enhanced privacy, **发送前预览** or changes to the recipient or attachments on retry can still require confirmation. **总是先对比** and **仅预览** keep your draft intact during optimization. Both settings still allow model requests. **仅预览** prevents QingGai from writing the result.

QingGai checks the proposed rewrite for direct conflicts with explicit amounts, units, names and prohibitions. When it detects a conflict, it keeps the original. Ordinary wording reminders allow in-place editing. If the model keeps the original or returns unchanged text, the workbench preserves your previous result and instructions without creating a new revision or copying text back. Checks can miss changes or flag valid rewrites. Review important details before sending.

You can inspect the recipient, masked text and selected context before sending. Search records within the current project, adopt an eligible result, revert a single change or undo that step. Earlier results retain their own comparison text and review notes. QingGai rechecks the selected context, preferences, project rules, budget and recipients before sending a request or starting a review. Retries keep confirmed clarifications. See [Build 27](v4/Build27.md) and [Build 28](v4/Build28.md) for earlier behavior and tests. The [Build 26 comparisons](v4/Build26.md) showed mixed results for downstream answers.

## Download QingGai 4.0.6

[Download the Apple silicon DMG](https://github.com/dapangzhou/QingGai/releases/download/v4.0.6/QingGai-4.0.6-arm64.dmg) · [Release notes and SHA-256](https://github.com/dapangzhou/QingGai/releases/tag/v4.0.6)

SHA-256  `6be9f69f47d767e99e412d38a034e32ba2cb8fb3c3fb5841cb6cc676e15c5e94`

Drag QingGai into Applications, eject the disk image and open the app from Applications. The build targets macOS 14 or later and uses ad hoc signing. It has no Apple notarization. macOS may block launch. Verify the source and review [Apple’s guidance](https://support.apple.com/en-us/102445) before proceeding. QingGai includes 30 presets and three custom API options. Existing OpenCode Go profiles remain available. Follow steps 1–3 below to get started.

## Earlier improvements in 4.0.3

QingGai handles long streams faster and checks privacy and request limits again after preview. Redaction now covers overlapping contact fields. Unexpected tool calls, ambiguous replies and oversized responses leave the draft intact. In a local test with 4,000 chunks, median receive and decode time fell from 482 ms to 39 ms. This test excludes cloud inference. See the [Build 24 results](v4/Build24.md).

## Using QingGai

Keep the ChatGPT or Codex composer focused while QingGai works. Without a conversation identifier, QingGai can still update a new or existing chat if it can continuously verify the original editor and focus. It then uses only the current draft or selection and skips the chat result cache. If the selection cannot be verified, submission stops. Switching away and back invalidates the pending write. The [Build 22 test results](v4/Build22.md) describe earlier coverage and limitations.

Choose **打开工作台** in the menu bar for a standalone editor. Open **深度访谈** yourself to add requirements. To import a selection without accessibility access, use **ChatGPT → Services → 轻改 · 打开选区**. Normal optimization updates the workbench only. Choose **复制草稿并返回** to copy the updated draft and return to chat. An explicit **优化并复制返回** option can also appear in the request preview when the current settings and selection permit it. Check the destination and selection, then press **⌘V** within 60 seconds. Use **⌘Z** in chat to undo a manual paste.

QingGai checks the draft, the selection boundaries and the merged text locally. It can stop before sending or inserting if the selection splits a combined character or emoji, crosses a protected project term, or triggers a sensitive-content check. The merged draft must fit within 16,000 UTF-16 code units. An emoji can take more than one unit.

When pasting a selection into chat, the clipboard fallback temporarily copies only the replacement passage, including its surrounding whitespace. Select All covers the whole draft. Rewriting the full draft or undoing a change can temporarily copy the entire draft, even if you edited only a passage. QingGai tries to restore the previous clipboard contents. Clipboard managers may retain them. **隐私优先** disables the fallback. When direct writing is unavailable, privacy settings or protected text can also prevent automatic undo. Check the original editor if a write or undo cannot be verified.

Candidate builds use separate settings, storage and Keychain entries. Quit them before using the stable app.

## If the star disappears in Codex

QingGai reconnects when Codex briefly exposes only its window during startup or a reload. The star stays at its saved position or appears near the lower-right corner. If the star is waiting for the editor, wait for automatic recovery or click the star to retry. While waiting, QingGai does not read your draft, contact a model or paste text. Once the editor is available, click the star to focus it. Click again with a draft in the editor to start a rewrite.

When upgrading, quit QingGai and back up the previous app before replacing it. You can keep your existing model profiles. macOS may ask you to confirm accessibility and Keychain access again.

## Build and launch

Use a Mac with Apple silicon, macOS 14 or later, Git, Xcode or Command Line Tools with a macOS SDK, and the ChatGPT desktop app. The deployment target is macOS 14. Compatibility depends on the desktop app’s accessibility tree.

```bash
git clone https://github.com/dapangzhou/QingGai.git
cd QingGai
bash build.sh "$HOME/Applications/轻改.app" && open "$HOME/Applications/轻改.app"
```

The build uses ad hoc signing by default and refuses to overwrite an existing app. After a rebuild macOS may ask for access again.

1. Click the wand in the menu bar. Open **轻改设置 → 常规设置** and grant access to the chat app you use when prompted. If macOS offers per-app permissions, select only the apps you need.
2. In **模型服务 → 添加服务**, choose a provider, check the model ID, enter your API key and click **保存并启用**. Each profile uses its own Keychain entry. The optional **测试连接** sends a short, potentially billable Ping request. Switch profiles from the menu bar. You can try the built-in demo under **外观与动画** without credentials.
3. In ChatGPT or Codex, click the star or press **Control–Option–P**. Right-click for one-time comparison. Global **总是先对比** locks this switch until disabled in **常规设置** or the menu bar. Use **Control–Option–D** to compare or **Control–Option–Z** to undo.

## What leaves your Mac

Option-click previews context locally. Smart selection normally reads the last 20 loaded turns. For some follow-ups, it can read up to 60 loaded turns locally. It expands the search only if the nearest 20 have no match and includes at most five selected turns. Fixed limits are 1, 3, 5 or 10. The panel’s **仅草稿** excludes history but may still include preferences and matched project notes. Shift-click, the toolbar’s **仅草稿** and isolation exclude all three. Isolation still permits a cloud provider. A rewrite sends the processed draft or selection and permitted attachments to your API endpoint. Smart and Deep modes may send the first rewrite for a second pass. These calls use your selected provider account. Automatic filters can miss sensitive content. Clipboard managers may retain text beyond the temporary insertion window.

Run `bash test.sh core` for offline checks, or `bash test.sh` for the full suite including graphical checks. No model key is needed for tests. The [3.6 evaluation](evaluation.md) examines rewrites. The [4.0 trial](v4/真实对照.md) also evaluates answers. Replaying fixed rewrites offline does not measure new answers.

This is an independent project with no official affiliation with OpenAI, OpenCode or DeepSeek.

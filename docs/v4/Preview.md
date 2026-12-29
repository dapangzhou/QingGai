# QingGai 4.0.0 preview for Apple silicon

Build 17 is a local evaluation build. It shares preview settings and storage with Build 16. Quit any older preview before launching this version. The supported deployment target starts at macOS 14. This build has a local development signature and has not been notarized. The everyday installation remains on 3.7.1.

Open **轻改 4 候选.app** to use the standalone editor. It uses a separate preferences domain and separate Keychain entries. Configure a model under **轻改设置 → 模型服务**, then use **预览发送内容** to inspect the first request. Use **深度访谈** for optional guided questions, or go directly to the editor. Check the result, compare changes and copy the version you prefer. You control when to send it.

Isolation omits context and preferences. Choose **仅本机** to restrict model requests to a loopback endpoint with an explicit port. The endpoint may itself forward requests. The app does not start a model. Sensitive-data detection is heuristic. Automatic archive and preference learning are off by default. Saved project content is encrypted locally. Manual saves persist until deleted.

In either ChatGPT or Codex mode, select draft text and choose **ChatGPT → Services → 轻改 4 · 打开选区**. This passes the selection to the editor. The unified app defaults to generic guidance in this workflow. You can select a target manually. Use **预览发送内容** to review the request. Choose **优化并返回** to copy the result and return to the host app if the editor is still focused, the clipboard is unchanged and no review is required. Imported selections exclude chat history, preferences and project notes. Alternatively, edit the draft and choose **复制草稿并返回**, or use **复制改写并返回** for the recommended version. Verify the destination and selection, then press ⌘V within 60 seconds. Use ⌘Z to undo. A newer clipboard entry takes priority over restoration. Reimport the selection after ten minutes or a restart of the chat app.

The standalone editor does not monitor chat windows or register global hotkeys. The Services workflow was tested in both modes of the same Mac app. Automatic insertion still requires system authorization and verified chat identity. It remains unverified, as does the separate legacy ChatGPT app. Keep the preview separate from the everyday installation.

Run **bash test.sh all** for offline regression. **bash Tests/loopback.sh** additionally needs Python 3 and exercises the production HTTP client against a temporary loopback fixture. Live model trials are excluded from both commands.

# QingGai 4.0.0 preview for Apple silicon

Build 15 is a local evaluation build. It shares preview settings and storage with Build 14. Quit any older preview before launching this version. The supported deployment target starts at macOS 14. This build has a local development signature and has not been notarized. The everyday installation remains on 3.7.1.

Open **轻改 4 候选.app** to use the standalone editor. It uses a separate preferences domain and separate Keychain entries. Configure a model under **轻改设置 → 模型服务**, then use **预览发送内容** to inspect the first request. Use **深度访谈** for optional guided questions, or go directly to the editor. Check the result, compare changes and copy the version you prefer. You control when to send it.

Isolation omits context and preferences. Choose **仅本机** to restrict model requests to a loopback endpoint with an explicit port. The endpoint may itself forward requests. The app does not start a model. Sensitive-data detection is heuristic. Automatic archive and preference learning are off by default. Saved project content is encrypted locally. Manual saves persist until deleted.

The preview does not attach to chat apps or register global shortcuts on normal launch. In the Codex window tested with Build 14 the composer was discoverable, but cross-chat identity could not be confirmed. Automatic insertion stays blocked in this case. Build 15 checks window and web document addresses and preserves selection state through review. Insertion and undo remain unverified in both desktop apps. The 12-case exercise did not demonstrate higher mean downstream quality, and rewrite latency exceeded its target. Keep the preview separate from the everyday installation.

Run **bash test.sh all** for offline regression. **bash Tests/loopback.sh** additionally needs Python 3 and exercises the production HTTP client against a temporary loopback fixture. Live model trials are excluded from both commands.

# ReadNotch

A lightweight, local-only, native SwiftUI macOS **Dynamic Island / Notch reading companion** built to turn those 1–3 minute gaps while AI coding agents run into actual reading instead of doomscrolling.

Works on **both** a MacBook's physical notch and as a **top-center virtual notch** on external monitors (like a 34" ultrawide) — with **zero screen blur** and **zero focus stealing**.

## Features (v0.1 Prototype)

- **Audiobook Read-Along (booksiveread compatible):** Drop or upload any folder produced by `scripts/audiobook` (`manifest.json` + `ch-NNN.mp3`, optional `cover.jpg`/`cover.png`). Plays audio (`0.75x–2.0x`), skips `±15s`, jumps chapters, and highlights text word-by-word synced to playback.
- **Silent Read Mode:** Keeps audio muted while the audiobook timing drives word-by-word read-along lighting.
- **WPM Auto-Reader:** Standalone word-by-word pacer (`120–500 WPM`, with punctuation cadence) that works on any audiobook manifest, `.txt`, or `.md` file — even with zero audio files.
- **AI Agent Trigger Hook (`127.0.0.1:47891`):** Automatically expands and resumes reading when an agent starts, then flashes `Agent done` and tucks away when it finishes:
  ```bash
  curl -s "http://127.0.0.1:47891/agent/start?name=Claude"
  curl -s "http://127.0.0.1:47891/agent/stop"
  curl -s "http://127.0.0.1:47891/status"
  ```
- **Multi-Monitor Friendly:** Switch between Active Screen (follows cursor), Primary Display, MacBook Built-in Notch, or External Monitor from the menu bar or Settings.
- **100% Local & Native:** Pure Swift + SwiftUI (`macOS 14+`), zero Electron, zero telemetry, no Apple Developer subscription needed to build locally.

## Build & Run Locally

```bash
cd macos-notch
swift test
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open build/ReadNotch.app
```

## Hook Example (Claude Code `~/.claude/settings.json`)

```json
{
  "hooks": {
    "UserPromptSubmit": [
      { "hooks": [{ "type": "command", "command": "curl -s 'http://127.0.0.1:47891/agent/start?name=Claude' >/dev/null || true" }] }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "command": "curl -s 'http://127.0.0.1:47891/agent/stop' >/dev/null || true" }] }
    ]
  }
}
```

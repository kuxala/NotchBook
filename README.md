# NotchBook

**Read while your AI agent runs.**

A lightweight, 100% local, native SwiftUI macOS Liquid Glass notch reader built to turn those 1–3 minute gaps while AI coding agents run into actual reading instead of doomscrolling.

🌐 **Website:** https://getnotchbook.vercel.app  
📦 **Latest Release:** [Download NotchBook.dmg](https://github.com/kuxala/NotchBook/releases/latest/download/NotchBook.dmg)

---

## Features

- **MacBook Notch & External Monitor Native:**
  - On MacBooks with a physical notch, seamlessly fuses into the hardware camera cutout with concave left/right ears (zero double-notch).
  - On external monitors (like a 34" ultrawide), tucks strictly inside the menu bar when collapsed and floats as an Ultra-Clear / Frosted / Glow Liquid Glass card when expanded — zero screen blur, never steals focus.
- **Audiobook Read-Along + WPM Auto-Reader:**
  - Drag & drop any audiobook folder (`manifest.json` + `ch-NNN.mp3`) for real MP3 playback (`0.75x–2.0x`) synced word-by-word, plus Silent Read-Along mode and a standalone WPM Auto-Reader (`120–500 WPM`) for `.txt`/`.md` files.
  - Full chapters & sections outline navigation.
- **Automatic Real Book Covers:** Detects local `cover.jpg`/`cover.png`, embedded MP3 artwork, or fetches & caches covers automatically via Open Library / Google Books.
- **Global Hotkeys (MX Master & Keyboard friendly — zero Accessibility prompts):**
  - `⌥⌘B` — Expand / Retract NotchBook from any app (bind directly to a mouse thumb button in Logi Options+)
  - `⌥⌘S` — Instant Bookmark / Save current passage to `~/Documents/NotchBook-Highlights.md` (configurable for Obsidian)
  - `⌥⌘P` — Global Play / Pause without leaving your terminal
- **Local AI Agent Hook (`127.0.0.1:47891`):**
  ```bash
  curl -s "http://127.0.0.1:47891/agent/start?name=Claude"
  curl -s "http://127.0.0.1:47891/agent/stop"
  curl -s "http://127.0.0.1:47891/bookmark"
  curl -s "http://127.0.0.1:47891/status"
  ```

---

## Install

### Option 1: Direct `.dmg` (macOS 14+)
1. Download [NotchBook.dmg](https://github.com/kuxala/NotchBook/releases/latest/download/NotchBook.dmg) and drag **NotchBook** into **Applications**.
2. Because NotchBook is free & open source (not Apple-notarized yet), clear Gatekeeper once:
   ```bash
   xattr -cr /Applications/NotchBook.app
   ```

### Option 2: Build from Source (~5s, zero Gatekeeper prompt)
Requires Xcode Command Line Tools (`swift` 6+, macOS 14+):
```bash
git clone https://github.com/kuxala/NotchBook
cd NotchBook
./scripts/build-app.sh
open build/NotchBook.app
```

---

## Claude Code Hook Example (`~/.claude/settings.json`)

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

## License

MIT

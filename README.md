<p align="center">
  <img src=".github/assets/notchbook.svg" width="76" alt="">
</p>

<h1 align="center">NotchBook</h1>

<p align="center">
  <strong>Read while your AI agent runs.</strong><br>
  A native macOS reader that opens in the notch when your agent starts<br>
  and saves your place when the work is done.
</p>

<p align="center">
  <a href="https://getnotchbook.vercel.app/"><strong>Try the interactive demo</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/kuxala/NotchBook/releases/latest/download/NotchBook.dmg">Download for macOS</a>
  &nbsp; · &nbsp; <a href="#build-and-run">Build from source</a>
  &nbsp; · &nbsp; <a href="#connect-your-agent">Connect your agent</a>
</p>

[![Interactive preview of NotchBook highlighting a passage from Dune above a code editor and an agent running tests](.github/assets/desktop.png)](https://getnotchbook.vercel.app/)

You ask your agent to fix a test. Your hand goes straight for a new tab. What if your book was already open?

NotchBook picks up where you left off, right above your editor. When the agent finishes, you hear a chime. Three seconds later, the reader pauses and folds away. **Pin it** if you want to finish the paragraph.

## Build and run

You’ll need **macOS 14 or later**, Git, and a Swift 6 toolchain.

```sh
git clone https://github.com/kuxala/NotchBook.git
cd NotchBook
./scripts/build-app.sh
open build/NotchBook.app
```

Or download [NotchBook.dmg](https://github.com/kuxala/NotchBook/releases/latest/download/NotchBook.dmg), drag **NotchBook** into Applications, and run `xattr -cr /Applications/NotchBook.app` once if Gatekeeper prompts. Look for the book icon in the menu bar. Open **Library & Settings** and click **Test Agent Trigger** to try the built-in *Meditations* sample. Click **Stop Test Agent** to watch the reader fold away.

On an external monitor, use **Notch Display** to choose a screen or follow the pointer. The reader sits at the top center even without a physical notch.

## Bring a book

| Mode | What you’ll see |
| --- | --- |
| **Audio** | Follow the highlighted words as the narrator reads. Adjust playback from 0.75× to 2× or skip 15 seconds in either direction. |
| **Silent** | Follow the same audiobook timing with the sound off. |
| **Auto-Read** | Set a pace from 120 to 500 words per minute, with pauses for punctuation. Start with any `.txt` or `.md` file. |

Choose **Import Text / Markdown** from the book menu, or drop a compatible audiobook folder onto the notch. For audio, the reader uses a [booksiveread manifest](Sources/ReadNotchCore/Models.swift) with sentence timings and matching chapter files.

```text
My Book/
├── manifest.json
├── ch-000.mp3
├── ch-001.mp3
└── cover.jpg       (optional)
```

## Connect your agent

NotchBook listens on `127.0.0.1:47891` while the app is open. Send the start request when your agent begins work and the stop request when it finishes.

```sh
curl -fsS 'http://127.0.0.1:47891/agent/start?name=Claude'
```

```sh
curl -fsS http://127.0.0.1:47891/agent/stop
```

<details>
<summary><strong>Claude Code</strong> · Open the reader on every prompt</summary>

Merge these entries into the `hooks` object in `~/.claude/settings.json`. Keep any hooks you already use. The commands time out after one second so you can keep working when NotchBook is closed.

```json
{
  "hooks": {
    "UserPromptSubmit": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "curl -fs --max-time 1 'http://127.0.0.1:47891/agent/start?name=Claude' >/dev/null || true"
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "curl -fs --max-time 1 http://127.0.0.1:47891/agent/stop >/dev/null || true"
          }
        ]
      }
    ]
  }
}
```

</details>

<details>
<summary><strong>Shell</strong> · Read while a build or test suite runs</summary>

Wrap a command in a subshell. The exit trap sends the stop signal even if the command fails.

```sh
read_while() (
  trap 'curl -fs --max-time 1 http://127.0.0.1:47891/agent/stop >/dev/null || true' EXIT
  curl -fs --max-time 1 'http://127.0.0.1:47891/agent/start?name=Terminal' >/dev/null || true
  "$@"
)

read_while swift build -c release
```

</details>

<details>
<summary><strong>Local API</strong> · All five endpoints</summary>

| Request | Effect |
| --- | --- |
| `GET /agent/start?name=Claude` | Start a session with an optional display name. |
| `GET /agent/stop` | End the session and signal completion. |
| `GET /toggle` | Toggle the current agent session. |
| `GET /bookmark` | Save the current passage to Markdown. |
| `GET /status` | Return the book title, progress, playback state, agent state, and reading mode. |

The [hook server](Sources/ReadNotch/AgentHookServer.swift) tracks one active session. If several agents run at once, the first stop request ends that session.

</details>

## Keep your hands on the keyboard

| Shortcut | Action |
| --- | --- |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>B</kbd> | Expand or collapse the reader |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>P</kbd> | Play or pause |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>S</kbd> | Save the current passage |

Highlights go to `~/Documents/NotchBook-Highlights.md` with the book, chapter, progress, and date. You can point the file at an Obsidian vault in **Library & Settings**.

## Under the hood

[SwiftUI and AppKit](Sources/ReadNotch) handle the overlay, menu bar, and playback. [ReadNotchCore](Sources/ReadNotchCore) handles imports, reading progress, timing, and highlights. The [interactive website](website/index.html) is a standalone HTML file with embedded sample audio.

Your reading progress stays on your Mac. When local artwork is missing, the [cover finder](Sources/ReadNotch/CoverFetcher.swift) can query Open Library and Google Books with the book title and author.

Run the core checks with `swift run ReadNotchSelfTest`. With Swift Testing installed, run the [test suite](Tests/ReadNotchCoreTests) with `swift test`.

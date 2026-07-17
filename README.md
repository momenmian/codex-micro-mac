# Codex Micro Panel

A floating, always-on-top control panel for your local [OpenAI Codex](https://developers.openai.com/codex)
agents on macOS — a software recreation of the Codex Micro desk keypad. One color-coded
tile per agent thread, one-tap approve/reject, a reasoning-effort dial, workflow presets,
and fully remappable global shortcuts.

> **Independent companion tool.** Not affiliated with, endorsed by, or a product of
> OpenAI or Work Louder. It talks only to the Codex installation on *your* Mac and
> never handles your OpenAI credentials (sign-in stays in Codex).

## What it does

- **Live Agent Keys** — a glowing keycap per local Codex thread, using the hardware's
  exact color language: **blue** thinking, **peach** (pulsing) needs your approval or
  has a question, **green** done/unread, **red** error, dim white when status is
  unknown. Visible over full-screen apps and on every Space.
- **One-tap control** — approve/reject pending agent requests, start a new task, stop
  a thread, jump to a thread in Codex — without leaving the app you're working in.
- **Reasoning dial** — pick the effort level applied to tasks you start from the panel.
- **Workflow presets** — Debug / Refactor / Review built in, all editable, plus your own.
- **Remappable everything** — every command has a global shortcut (defaults ⌃⌥C/A/R/N/S/M),
  recordable in Settings, resettable to factory layout.
- **Menu bar resident** — no Dock icon; the menu bar glyph mirrors aggregate agent
  status; launch at login optional.

## Requirements

- Apple Silicon Mac, macOS 14+
- [Codex](https://developers.openai.com/codex) installed and signed in (`codex login`)
- To build: Swift 6 toolchain (Xcode 16, or Command Line Tools — see note below)

## Build & run

```bash
make build          # debug build
make test           # full test suite (54 tests, no live Codex needed)
make app            # assembles dist/CodexMicroPanel.app (release)
open dist/CodexMicroPanel.app
```

No Codex on the machine? Run the UI with scripted demo data:

```bash
CMP_FIXTURE=1 .build/debug/CodexMicroPanel
```

**Command Line Tools note**: `make test` passes extra linker flags because the CLT
keeps the Swift Testing interop dylib off the default search path. With full Xcode
installed, plain `swift test` also works.

## Architecture (short version)

Everything Codex-facing goes through one seam, `CodexBridging`
([CodexMicroPanel/CodexBridge/](CodexMicroPanel/CodexBridge/)): the production
implementation spawns `codex app-server` and speaks JSON-RPC 2.0 over stdio — the
same protocol OpenAI's IDE extensions use — while tests replay recorded transcripts
through the identical client. Thread states are event-driven (no polling); when the
connection drops, tiles show a distinct "unknown" state rather than a stale color.

Design documents live in [specs/001-floating-codex-companion/](specs/001-floating-codex-companion/).

## Privacy

No telemetry, no network calls of any kind: the app's only I/O is the local `codex`
process, `~/.codex/sessions` (read-only change detection), and macOS itself.

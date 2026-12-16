<p align="center">
  <img src="assets/hero-banner.svg" alt="Freely Banner" width="100%">
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2563EB?style=flat-square" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-0F172A?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-334155?style=flat-square" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Stack-Swift%20%2B%20Python-475569?style=flat-square" alt="Swift + Python">
  <img src="https://img.shields.io/badge/Local%20LLM-Qwen%20%2F%20Ollama%20%2F%20MLX-0284C7?style=flat-square" alt="Local LLM">
  <img src="https://img.shields.io/badge/WeChat-Deep%20Integration-07C160?style=flat-square" alt="WeChat Integration">
</p>

<p align="center">
  <b>Freely</b> is a minimalist porcelain-white macOS AI desktop companion that sees your screen, understands Accessibility trees, and executes real tasks smoothly with a <b>144 Hz virtual pointer</b>—without hijacking your physical mouse.
</p>

---

## Screenshots

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/freely-settings.png" alt="Freely Models and Brain Settings" width="100%">
      <br><sub><b>Models &amp; Brain</b>: Clean Local / Cloud toggle with manual Return/Confirm probing—zero noisy background polling</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/freely-pointer.png" alt="Freely 144Hz Virtual Pointer Settings" width="100%">
      <br><sub><b>144 Hz Pointer &amp; Appearance</b>: Razor-sharp virtual cursor lock, sapphire ripple states, and screen annotation controls</sub>
    </td>
  </tr>
</table>

---

## Highlights

- **Minimalist Porcelain Settings & Capsule Bar**
  - Dual-pane Apple-style porcelain UI paired with a lightweight menu-bar capsule bar and middle-click gestures (open / submit / hold 0.65s for emergency stop).
  - Simplified **Local Model** vs **Cloud API** switcher that detects loaded endpoints cleanly only when confirmed.
- **144 Hz Virtual Pointer & Non-Intrusive Background Execution**
  - Prefers zero-cursor-move Accessibility / PID event delivery; automatically falls back to millisecond HID-restore clicks for Qt or custom web views and snaps back immediately.
  - Optional native-cursor fusion with sapphire concentric ripples while listening or thinking, and instant human takeover at any moment.
- **Local & Cloud Brain Agnostic**
  - Works out of the box with local OpenAI-compatible servers (Qwen 3.8 / Qwen 4, Ollama, oMLX, LM Studio) as well as OpenAI, Anthropic, Google Gemini, Volcengine Ark, OpenRouter, and Codex CLI subscriptions.
- **Deep macOS WeChat Integration**
  - **Resolution-Independent Vision Locator**: Adapts dynamically to any WeChat window bounds and scale.
  - **Strict Recipient Guard**: Verifies `chat_header` (including homophone tolerance) before typing or sending any message to prevent cross-chat accidents.
  - **Atomic Long-Press for Text-Only Moments**: Introduces `long_press X Y [MS]` (default 2200 ms) and auto-upgrades camera clicks on text-only Moments tasks so the text composer opens reliably instead of the photo picker.
  - **Clipboard-Preserving File & Sticker Sending**: Snapshots and restores the user's clipboard around Desktop file transfers and navigates directly to the `♡` favorites sticker tab.
- **Browser Dedup & Safety Gate**
  - Prevents redundant URL re-opens or unsolicited `Cmd+R` refreshes mid-browsing, while gating irreversible operations (send, delete, pay, passwords) behind explicit confirmation.

---

## Architecture

```mermaid
flowchart LR
  U["Voice / Capsule Input"] --> UI["macOS Menu Bar App (Swift / Freely.app)"]
  UI -->|"Live Frames + AX Tree + WeChat UI Map"| WS["Local WebSocket Orchestrator (Python)"]
  WS -->|"Visual Context + Action Grammar"| LLM["Brain Model (Local Qwen / Ollama / MLX or Cloud API)"]
  LLM -->|"Streaming Line Commands (click / long_press / type / copy)"| GUARD["Dispatch Guards & Safety Gate"]
  GUARD -->|"Verified Atomic Commands"| EXEC["Swift Executor (AX Background / HID Restore)"]
  EXEC -->|"144Hz Virtual Pointer & Ripple Feedback"| UI
```

---

## Supported Models & Providers

| Category | Providers / Runtimes | Setup | Best For |
| :--- | :--- | :--- | :--- |
| **Local Endpoints** | Qwen 3.8 / Qwen 4, Ollama, oMLX, LM Studio | Enter endpoint URL (e.g. `http://127.0.0.1:18888/v1`) and press Return / Confirm | Private, zero-cost, low-latency desktop automation |
| **Cloud APIs** | OpenAI, Anthropic, Google Gemini, Volcengine Ark, OpenRouter | Switch to **Cloud API** and save your API key in macOS Keychain | Complex multi-step web workflows & reasoning |
| **CLI Subscription** | Codex CLI (ChatGPT subscription) | Reuses existing local Codex CLI sign-in without a separate API key | Running with an active ChatGPT subscription |

---

## Requirements & Build from Source

- **macOS 14.0+** (Apple Silicon recommended), **Xcode Command Line Tools**, **Python 3.11+** (3.13 recommended)
- Grant **Accessibility** and **Screen Recording** permissions to `Freely.app` in **System Settings → Privacy & Security**
- First launch automatically adds a Desktop shortcut (`~/Desktop/Freely.app`) for quick access, and supports one-click Launch at Login from the menu bar or Settings

```bash
git clone https://github.com/jenmenxu-ctrl/Freely.git
cd Freely

# Create .venv, install brain + local-stt dependencies, write brain.json,
# and build + sign Freely.app with a persistent local certificate
FREELY_LOCAL_SIGN=1 ./scripts/install.sh

# Install into /Applications and launch
ditto app/build/Freely.app /Applications/Freely.app
open -a /Applications/Freely.app

# Run Swift & Python tests
cd app && swift test --filter "FreelyCoreTests|BrainProcessTests|KeychainDraftTests"
cd .. && PYTHONPATH=. .venv/bin/pytest tests/test_guards.py tests/test_commands.py tests/test_brain.py
```

---

## License

- **Author**: `jenmenxu`
- **License**: [MIT License](LICENSE)

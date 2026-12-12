# Automatic Emoji Creator

A lightweight, 100% `.exe`-free Windows desktop tool that turns any image (`.png`, `.jpg`, `.jpeg`, `.gif`, `.bmp`, `.tif`) into platform-ready emojis, automatically crops outer margins, enforces each platform's dimensions and file-size caps, and organizes outputs into platform & theme folders.

## Supported Platforms

| Platform | Output Dimensions | Max File Size | Naming Rules |
| :--- | :--- | :--- | :--- |
| **Microsoft Teams** | `128×128` PNG | `< 256 KB` | `1–50` chars (`a-z`, `0-9`, `-`, `_`) |
| **Slack** | `128×128` PNG | `< 128 KB` | `a-z`, `0-9`, `-`, `_` |
| **Discord** | `128×128` PNG | `< 256 KB` | `>= 2` chars (`a-z`, `0-9`, `_`) |
| **Google Chat** | `128×128` PNG (`64–500` px) | `< 256 KB` | `a-z`, `0-9`, `-`, `_` |
| **Twitch** | `112×112` transparent PNG | `<= 1 MB` | `a-z`, `0-9`, `-`, `_` |
| **YouTube** | `48×48` PNG | `< 1 MB` | `3–10` alphanumeric chars |
| **Telegram** | `100×100` PNG | `<= 512 KB` | `a-z`, `0-9`, `-`, `_` |
| **Custom** | `128×128` max-quality PNG | No cap | `a-z`, `0-9`, `-`, `_` |

## Installation

1. Download `AutomaticEmojiCreator.zip` from [Releases](../../releases/latest).
2. Extract and double-click `Install-AutomaticEmojiCreator.bat`.
3. Drag & drop images onto the **Automatic Emoji Creator** desktop shortcut (or double-click it to open the drop window), pick your target platform, and save.

Outputs are saved to `Pictures\Automatic Emoji Creator\<Platform>\`.

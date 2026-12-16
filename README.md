<p align="center">
  <img src="docs/icon.png" width="128" alt="App icon">
</p>

<h1 align="center">Simple Mac Claude Usage</h1>

<p align="center">A tiny macOS menu bar app that shows your Claude plan usage next to your Wi‑Fi icon.</p>

<p align="center">
  <img src="docs/screenshot.png" width="600" alt="The menu bar dropdown showing session and weekly limits and Claude Code token counts">
</p>

The menu bar shows how much of your current 5‑hour session you've used (for example `✦ 5%`). Click it to see:

- **Plan limits**: how much of the 5‑hour session and weekly limits you've used, with reset times. These are the same numbers Claude Code's `/usage` shows. Bars turn orange at 70% and red at 90%.
- **Claude Code tokens on this Mac**: input, output and cache tokens by model, for today and the last 7 days, read from `~/.claude/projects`.
- Refresh, a link to claude.ai's usage page, and Quit. The app also refreshes by itself every 5 minutes.

It's one Swift file, has no dependencies, uses about 40 MB of memory and sits at ~0% CPU when idle.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode Command Line Tools (`xcode-select --install`)
- [Claude Code](https://claude.com/claude-code), logged in with a Claude subscription (Pro/Max)

## Install

```bash
git clone https://github.com/Brayantcw/simple-mac-claude-usage.git
cd simple-mac-claude-usage
./build.sh --install
```

This builds `ClaudeUsageBar.app`, copies it to `/Applications` and launches it. Run `./build.sh` without the flag to only build it into `build/`.

To start it at login, add it in **System Settings → General → Login Items**.

The first time it runs, macOS may ask to let it read the `Claude Code-credentials` Keychain item. Choose **Always Allow**.

## How it works

- **Plan limits** come from `https://api.anthropic.com/api/oauth/usage`. The app calls it with the OAuth token Claude Code keeps in your Keychain. The token is read with `/usr/bin/security` and is never stored or sent anywhere else.
- **Token counts** come from parsing the Claude Code session logs (`~/.claude/projects/**/*.jsonl`). Duplicate entries are removed by message id.

## Caveats

- The usage endpoint is **undocumented** and could change or stop working at any time.
- The app doesn't refresh your login token. When it expires, open Claude Code once and the app will work again.
- Token counts only cover Claude Code on this Mac, not chats on claude.ai. The plan-limit percentages include everything.
- This is an unofficial community project and isn't affiliated with Anthropic.

## Icon

The icon is drawn in code. To change it, edit `scripts/make-icon.swift` and run `swift scripts/make-icon.swift`. This rewrites `Resources/AppIcon.icns` and `docs/icon.png`.

## Screenshot

The README image is made from a raw ⌘⇧4 screenshot of the open dropdown: `swift scripts/make-screenshot.swift <raw.png> docs/screenshot.png`.

## Uninstall

```bash
pkill -x ClaudeUsageBar; rm -rf /Applications/ClaudeUsageBar.app
```

## License

MIT

<p align="center">
  <img src="docs/images/icon.png" width="112" alt="bananaShell icon">
</p>

<h1 align="center">bananaShell</h1>

<p align="center">
  <b>The macOS terminal that keeps running after you quit it.</b><br>
  Split grids, a terminal in the notch, and alerts when your coding agent finishes.
</p>

<p align="center">
  <a href="https://github.com/howon-kim/bananaShell/releases/latest"><img src="https://img.shields.io/github/v/release/howon-kim/bananaShell?label=release&color=f5c518" alt="Latest release"></a>
  <a href="https://github.com/howon-kim/bananaShell/releases"><img src="https://img.shields.io/github/downloads/howon-kim/bananaShell/total?color=f5c518" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Apple-notarized-black?logo=apple" alt="Notarized by Apple">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/howon-kim/bananaShell" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> ·
  <a href="docs/GUIDE.md"><b>Guide</b></a> ·
  <a href="https://decultureware.com/apps/bananashell"><b>Website</b></a> ·
  <a href="https://github.com/sponsors/howon-kim"><b>Sponsor</b></a>
</p>

<p align="center">
  <img src="docs/images/screenshot.png" width="860" alt="bananaShell window with three terminals: a coding agent beside a dev server and a git log">
</p>

## Install

```sh
brew install --cask howon-kim/tap/bananashell
```

Or download the `.dmg` from [Releases](https://github.com/howon-kim/bananaShell/releases/latest) and run `brew install tmux`.

Requires macOS 13 or later. Updates install automatically. If Homebrew says the tap is untrusted, run `brew trust howon-kim/tap` first.

## Features

### Sessions that outlive the app

Quit bananaShell, or let it update itself, and your shells and processes keep running. The next launch reconnects to them with the same windows, layout and scrollback. Close a terminal when you are done with it, and only then does it end.

### Groups, pages and grids

<img src="docs/images/groups.png" width="250" align="right" alt="Edit Group window with a sun icon for the Weather group and a list of 387 icons to search">

- **A group for each project**, with a name, one of 387 icons and its own terminal colors.
- **Split by dragging.** Drop a terminal on another's edge, then drag the dividers to resize.
- **Move anything.** Drag terminals, pages and groups within a window or to another one.
- **Type in several terminals at once.** <kbd>⌘</kbd>-click their title bars to select them, and press <kbd>Esc</kbd> to stop.
- **See what is busy.** Each group shows the CPU and memory its terminals use together.

<br clear="right">

### Vertical tabs

<p align="center">
  <img src="docs/images/vertical-tabs.png" width="860" alt="bananaShell with a sidebar listing the Weather, Servers and Notes groups with their pages and terminals">
</p>

Keep the tabs along the top, or move them to a sidebar that lists every group, page and terminal. A turning yellow ring marks a Claude that is working, and a green dot one that waits for you. Drag the sidebar's edge to resize it. Make it narrow and only the group icons stay, with each group's terminals one hover away:

<p align="center">
  <img src="docs/images/vertical-tabs-slim.png" width="860" alt="The same window with a slim sidebar of group icons and the Weather group's terminals in a floating list">
</p>

### Made for coding agents

<p align="center">
  <img src="docs/images/alert.png" width="640" alt="Alert below the notch: Claude finished Cache forecasts in weather-api, with the start of its reply and an Open Terminal button">
</p>

When Claude Code, Codex or Grok finishes, an alert appears at the notch. Point at it to read the start of the reply, and click to go to that terminal. Missed it? The terminal and its group stay marked until you look. You can also get alerts in Notification Center instead.

Plan limits that Claude, Cursor and Grok report appear as small bars in the terminal's title bar, beside its CPU and memory.

### A terminal in the notch

<p align="center">
  <img src="docs/images/notch.png" width="640" alt="Notch terminal showing a dev server, with tabs for the other terminals and groups">
</p>

Press <kbd>⌃</kbd><kbd>`</kbd> in any app to drop your current terminal down from the notch, and again to put it away. It is the same live session as in the window. Macs without a notch have it too, at the top of the screen.

### API keys, without pasting them

<p align="center">
  <img src="docs/images/keys.png" width="440" alt="Window asking to allow npm run dev to use the OpenAI key, with Allow Once and Don't Allow">
</p>

Store API keys and `.p8` files in the macOS Keychain, and generate SSH keys. The `banana` command lends a saved key to one command at a time, after you approve it:

```sh
banana keys add --name OpenAI --from .env --var OPENAI_API_KEY
banana keys run OpenAI --env OPENAI_API_KEY -- npm run dev
```

Claude knows this command, so you can ask it to save or use a key without pasting the value into the chat. bananaShell never prints a value, but a command you allow can read it.

### Themes

<p align="center">
  <img src="docs/images/themes.png" width="860" alt="Themes page with the current colors and prompt above previews of Catppuccin themes">
</p>

Preview hundreds of color schemes and prompts, including Oh My Posh and Starship, before you apply one. Mix colors and prompts, or take a complete theme.

### Extensions

<p align="center">
  <img src="docs/images/extensions.png" width="860" alt="Extensions page with categories such as Usage, Typing and Command Colors, and a preview of AI Usage">
</p>

Add suggestions, syntax colors, history search, Vim keys and more to zsh with one click. **Xcode Quick Build** adds `xb`, which builds and runs your open Xcode projects from any folder.

## Shortcuts

| Keys | Action |
| --- | --- |
| <kbd>⌘</kbd><kbd>T</kbd> · <kbd>⌘</kbd><kbd>P</kbd> · <kbd>⌘</kbd><kbd>G</kbd> | New terminal, page or group |
| <kbd>⌘</kbd><kbd>1</kbd>–<kbd>9</kbd> | Go to a terminal on the page |
| <kbd>⌥</kbd><kbd>1</kbd>–<kbd>9</kbd> | Go to a page in the group |
| <kbd>⌃</kbd><kbd>1</kbd>–<kbd>9</kbd> | Go to a group |
| <kbd>⌃</kbd><kbd>`</kbd> | Show or hide the notch terminal |
| <kbd>⌘</kbd>-click a title bar | Select terminals to type in together |

Hold <kbd>⌘</kbd> to see the numbers on terminals, pages and groups. These are the defaults; you can change the keys in **Settings › Keyboard shortcuts**.

## Docs

- [Guide](docs/GUIDE.md): every feature and shortcut in detail
- [Build from source](docs/GUIDE.md#build-from-source): with Xcode or `swift run`
- [Releasing](docs/RELEASING.md): for maintainers

Found a bug or have an idea? [Open an issue](https://github.com/howon-kim/bananaShell/issues).

## Sponsors

bananaShell is free and built in my spare time. [Sponsoring](https://github.com/sponsors/howon-kim) keeps every release signed, notarized and maintained.
Sponsors at the **Bunch** tier ($8/month) and above are listed here, and **Tree** sponsors ($25/month) are also thanked in each release's notes.

<!-- sponsors:start -->
No sponsors yet. [Be the first](https://github.com/sponsors/howon-kim) 🍌
<!-- sponsors:end -->

## License

[MIT](LICENSE). Third-party components are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

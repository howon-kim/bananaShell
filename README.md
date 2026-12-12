<p align="center">
  <img src="docs/images/icon.png" width="128" alt="bananaShell icon">
</p>

<h1 align="center">bananaShell</h1>

<p align="center">
  A macOS terminal whose sessions survive quitting the app.<br>
  Split grids, a drop-down notch terminal, and alerts when your coding agent finishes.
</p>

<p align="center">
  <a href="https://decultureware.com/apps/bananashell"><b>Website</b></a> ·
  <a href="https://github.com/sponsors/howon-kim"><b>Sponsor</b></a>
</p>

<p align="center">
  <a href="https://github.com/howon-kim/bananaShell/releases/latest"><img src="https://img.shields.io/github/v/release/howon-kim/bananaShell?label=release&color=f5c518" alt="Latest release"></a>
  <a href="https://github.com/howon-kim/bananaShell/releases"><img src="https://img.shields.io/github/downloads/howon-kim/bananaShell/total?color=f5c518" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple-notarized-black?logo=apple" alt="Notarized by Apple">
  <a href="https://github.com/sponsors/howon-kim"><img src="https://img.shields.io/github/sponsors/howon-kim?label=sponsors&logo=githubsponsors&color=ea4aaa" alt="GitHub Sponsors"></a>
  <a href="https://github.com/howon-kim/homebrew-tap"><img src="https://img.shields.io/badge/homebrew-cask-orange?logo=homebrew" alt="Homebrew cask"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/howon-kim/bananaShell" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/images/screenshot.png" width="860" alt="bananaShell window with three terminals: a coding agent beside a dev server and a git log">
</p>

## Features

- **Persistent sessions**: shells and running processes keep going after you quit, and reconnect with your layout on the next launch.
- **Groups, pages and grids**: drop a terminal on another's edge to split it, drag the dividers to resize, and move tabs, pages and groups between windows.
- **Notch terminal**: press <kbd>⌃</kbd><kbd>`</kbd> from any app to drop the current terminal down from the notch.
- **Agent alerts**: get a notch card when Claude Code, Codex or Grok finishes, with a preview of the reply.
- **Usage at a glance**: see each terminal's CPU and memory, and the plan limits Claude, Cursor and Grok report.
- **Automations**: record a terminal session once, then replay it on a schedule. It asks you when a prompt needs an answer.
- **Themes and extensions**: browse prompts, color schemes and zsh plugins with previews, including Oh My Posh and Starship.
- **Xcode Quick Build**: install the extension, then run `xb` to build and run your open Xcode projects from any folder.
- **Keys**: generate SSH keys and store API keys in the macOS Keychain.

<p align="center">
  <img src="docs/images/notch.png" width="640" alt="Notch terminal dropped down from the MacBook notch">
</p>

## Install

```sh
brew install --cask howon-kim/tap/bananashell
```

Or download the `.dmg` from [Releases](https://github.com/howon-kim/bananaShell/releases/latest) and run `brew install tmux`.

Requires macOS 13 or later. Updates install automatically.
If Homebrew says the tap is untrusted, run `brew trust howon-kim/tap` first.

## Docs

- [Guide](docs/GUIDE.md): every feature and shortcut in detail
- [Releasing](docs/RELEASING.md): for maintainers

## Sponsors

bananaShell is free and built in my spare time. [Sponsoring](https://github.com/sponsors/howon-kim) keeps every release signed, notarized and maintained.
Sponsors at the **Bunch** tier ($8/month) and above are listed here, and **Tree** sponsors ($25/month) are also thanked in each release's notes.

<!-- sponsors:start -->
No sponsors yet. [Be the first](https://github.com/sponsors/howon-kim) 🍌
<!-- sponsors:end -->

## License

[MIT](LICENSE). Third-party components are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

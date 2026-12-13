# Block Pet Monitor (方塊寵物監控)

A small blocky desktop panel for macOS. It shows how your Mac is doing, and a voxel pet lives in it. You can feed the pet, level it up, defend it from monsters, and ask it to do things on your computer through [Claude Code](https://claude.com/claude-code).

Written in Swift with AppKit and SceneKit. No external packages.

> **The app's interface is in Traditional Chinese only.** The button guide below explains what everything does.

<p align="center"><img src="docs/images/panel.png" width="320" alt="The panel: a pet in a meadow above bars for CPU, memory, disk and battery"></p>

## Features

**System monitor**
- CPU, memory, free disk space, battery health and charge cycles
- The apps using the most memory
- The pet reacts when the Mac is busy, short of memory or warm

**Pets**
- Four pets: dog, cat, dragon and bear. Each has its own name, level and hunger
- Ten levels, with a new form at levels 3 and 6
- Gear for you and your pet, and a den that grows from a cardboard box into a palace
- Day and night, and a third-person view where you walk around as an adventurer

**Monster raids**
- Seven waves, ending with a boss, and six skills per pet
- Pets fight on their own, and you can help
- A pet that falls goes back to level 1 but keeps its gear
- Raids can be made rarer or turned off

**Chat (optional)**
- Ask the pet to find files, open apps, look things up, or work on documents
- Commands and file changes that need permission appear on a card for you to accept or decline
- Start a new conversation while another is still working, with up to three at once
- Conversations can have a role: robotics expert, paper researcher, or maintainer of this app

| Grown-up pets | Gear and third person | Night |
|---|---|---|
| ![A cat in its final form](docs/images/cat.png) | ![The adventurer and a dragon wearing gear](docs/images/gear.png) | ![A dog at night](docs/images/night.png) |
| **Golems** | **Wisps** | **The boss** |
| ![Three stages of golem](docs/images/golem.png) | ![Three stages of wisp](docs/images/wisp.png) | ![The boss](docs/images/boss.png) |

## Requirements

- A Mac with Apple silicon (Intel is not supported)
- macOS 14 or later. It was developed and tested on one M2 MacBook with 8 GB of memory running macOS 27; other Macs and versions are untested
- For chat only: Claude Code or the Claude desktop app, installed and signed in. Chat counts toward your own Claude usage. Everything else works without it

## Install

### Option 1: Download the app

1. Download `BlockPet-5.1.zip` from the [Releases page](https://github.com/GuanRuLai/block-pet-monitor/releases) and unzip it.
2. Move `方塊寵物監控.app` to your Applications folder.
3. Open it. macOS will block it the first time, because the app is not signed with a paid Apple developer certificate or notarized by Apple.
4. If you trust it, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

If you would rather not bypass that warning, build it yourself instead.

### Option 2: Build it yourself

You need Apple's Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/GuanRuLai/block-pet-monitor.git
cd block-pet-monitor
zsh build.sh
open "方塊寵物監控.app"
```

The build also draws the icon and renders all the sounds and music.

The app has no Dock icon. Look for the panel in the bottom-right corner and the pet's face in the menu bar. It does not start at login by itself.

## Button guide

| Button | Meaning | What it does |
|---|---|---|
| 對話 | Chat | Talk to your pet through Claude Code |
| 餵食 | Feed | Give it food. During a raid, this heals it |
| 玩球 | Play ball | Throw a ball. During a raid, this dazes the strongest monster |
| 睡覺 | Sleep | Put the pet to bed or wake it |
| 偵查 | Inspect | List the apps using the most memory |
| 背包 | Bag | Gear, pets and skills |
| 垃圾桶 | Trash | Empty the Trash, after a 5-second countdown you can cancel |

The small buttons on the right of the scene change the view, time of day and sound, shrink the panel, and hide it. Click the menu bar icon for more settings, including raids (怪物侵襲), window position (視窗位置) and Quit (結束).

In third person, use WASD or the arrow keys to walk, `E` to attack, `F` to switch between back and front view, and `Esc` to leave.

## Permissions and privacy

macOS may ask for these. You can decline any of them and keep using the rest of the app:

- **Notifications:** raid warnings and results
- **Control Finder:** counting and emptying the Trash
- **Desktop, Documents and Downloads:** only when you ask the pet to work with files there

The app has no analytics and makes no network requests of its own. When you use chat, your messages and whatever Claude reads to answer them are sent to Anthropic by Claude Code, under your own account.

Chat can run real commands on your Mac. Read each card before you accept it. **Emptying the Trash is permanent.**

Pet progress is stored in macOS preferences under `local.blockpet`. Other files are in `~/Library/Application Support/BlockPet`.

## For developers

- [How it was made](docs/HOW_IT_WAS_MADE.md): the story, the architecture and the lessons learned
- [維護手冊.md](維護手冊.md): the maintenance handbook, in Traditional Chinese

The app can also help maintain itself. For the maintainer role to work, the source has to be in this exact folder:

```sh
git clone https://github.com/GuanRuLai/block-pet-monitor.git "$HOME/Library/Application Support/BlockPet/Project"
```

Open the app once and wait a few seconds before running anything in `tools/`. `zsh tools/check.sh` builds a test copy and runs the basic tests against made-up data, not your own pets. `tools/install.sh` prepares a new version, which the app then swaps in by itself. This setup has only been used on the original Mac.

## License

[MIT](LICENSE). The characters, monsters, sounds and music are original.

This is an independent project. It is not affiliated with or endorsed by Anthropic, Apple, Mojang or Microsoft.

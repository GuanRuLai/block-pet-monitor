# How it was made

Block Pet Monitor was built between 8 and 13 December 2026 in one long conversation with Claude. The owner, who does not write code, described what they wanted, tried each version and said what felt wrong. Claude wrote the Swift code, the tests and the tools.

It was made on an M2 Mac with 8 GB of memory, using only Apple's Command Line Tools. Xcode and third-party packages were never needed.

## How it grew

| Version | What changed |
|---|---|
| Up to 3.0 | The monitor panel, chat with Claude, day and night, four pets, third person, gear, evolution, sound |
| 3.1 | Front view, a hand that throws things, flying dragons |
| 4.0 | Monster raids, pet skills, ten levels of den |
| 4.1 | Raid notifications can be turned off |
| 4.2 | Trash button, random naps, a panel that steps out of the way |
| 4.2.1 | Fixed the panel vanishing when the desktop was shown |
| 4.3 | Battery and temperature, with a weekly battery reward |
| 4.4 and 4.5 | Conversation history, deleting conversations, the `/` command menu |
| 4.6 | Pointing-hand cursor, arrow keys in the `/` menu |
| 4.7 | Skills for Excel, Word, PowerPoint, PDF and GitHub |
| 4.8 | Every GitHub command needs its own approval |
| 4.9 | Roles for conversations |
| 5.0 | The app can help maintain itself, with automatic rollback |
| 5.1 | Conversations keep working in the background, and copying works with a Bopomofo keyboard |

## How it works

**The panel** is a borderless AppKit window with a SceneKit scene inside. `Panel.swift` draws the interface, `World.swift` the meadow, and `Species.swift` builds the animals out of boxes.

**The monitor** (`SystemStats.swift`) only reads. CPU and memory come from the same kernel counters other monitors use, sampled every two seconds. Drawing and sampling stop when the panel is hidden or fully covered.

**Battles** are split in two. `Battle.swift` holds the rules and knows nothing about drawing, so the same code runs on screen, behind a hidden panel and in the balance tests. `Arena.swift` and `Monster.swift` draw the result.

**Sound** is not recorded. `Bake.swift` composes and renders every effect and piece of music while the app is being built.

**Chat** runs the Claude Code command line tool already on the Mac, using the owner's own sign-in, and exchanges JSON messages with it. When Claude Code asks for permission, `Brain.swift` turns the request into a card on screen. Nothing in that file approves a request by itself. Each conversation has its own process, so one can keep working while you start another.

**Updating itself** takes three steps. `tools/install.sh` builds and tests a new version. When the conversation's turn ends, the app hands over to `tools/swap.sh` and quits. The script swaps the app, opens the new one and waits for it to report that it is running. If that does not happen within 30 seconds, the old version comes back.

## Source map

| Files | What they cover |
|---|---|
| `main.swift`, `Panel.swift`, `PixelArt.swift` | Windows, menu, interface, pixel icons |
| `SystemStats.swift`, `Battery.swift`, `Trash.swift` | Monitoring, battery reward, Trash |
| `Pet.swift`, `Species.swift`, `Den.swift`, `Bag.swift`, `Player.swift`, `World.swift` | Pets, progress, gear, the adventurer, the scene |
| `Battle.swift`, `Arena.swift`, `Monster.swift`, `Raid.swift` | Rules, drawing, monsters, scheduling |
| `Brain.swift`, `Chat.swift`, `Roles.swift`, `Skills.swift`, `History.swift` | Claude Code, chat, roles, skills, past conversations |
| `Sound.swift`, `Bake.swift` | Playing and making sound |
| `Upkeep.swift`, `SelfTest.swift` | Updating itself, automatic tests |

## Lessons learned

- **An app cannot replace itself while its own chat is doing the work.** The chat is a child process, so quitting the app ends the conversation. The swap has to happen from outside, after the turn is over.
- **Window levels are subtle.** A panel at the normal level gets pushed away by macOS's "show desktop". Resting just above the desktop icons solved it.
- **Loose tests are worse than none.** Three battle tests turned out to pass no matter what, and had to be rewritten.
- **Never test on the real thing.** Tests use a separate set of saved data and a pretend Trash.
- **Approval needs care.** Cards ignore acceptance for the first 0.7 seconds to prevent accidental clicks, invisible characters are spelled out, and broad permissions are never offered.
- **Shortcuts depend on the keyboard layout.** With a Bopomofo keyboard, the C key reported "ㄏ", so Command-C did nothing until the app checked for both.
- **Small Chinese text needs extra pixels.** Drawn at the same scale as the pixel art, it was unreadable.

## Measured use

With the panel visible and idle, version 4.0 used about 2% CPU and 60 to 90 MB of memory on the original Mac. A battle used about 25% of one core. Later versions were not measured again for this document.

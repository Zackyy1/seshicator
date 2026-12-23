<img src="assets/icon.png" width="96" alt="">

# Seshicator

A "dynamic island" for macOS and Windows that shows what every running Claude Code terminal session is doing.

<img src="assets/hover.png" width="555" alt="The island on hover: current activity, session name, time in state and usage forecast">

- **Collapsed:** status (working / needs input / done / idle) and 5-hour + weekly usage rings. While
  subagents run, each side grows one slot; the left shows how many are running.
- **Hover:** full activity line, session name, time in the current state and current step, subagent count,
  a usage forecast ("5h limit at 15:42 · in 1h 12m" or "5h ≈ 64% at reset"), and focus controls.
- **Click:** a focus card, all sessions with their last prompt and recent steps, usage bars with forecasts, quit button.
- **Finish pulse:** green hairline when a turn ends; amber when Claude asks you something (permission
  prompts, `AskUserQuestion`, plan approval).

## Install

You need [Claude Code](https://code.claude.com). Download the one file for your system from the
[Releases page](https://github.com/Zackyy1/seshicator/releases/latest):

| System | File |
|---|---|
| macOS 14 or later, Apple silicon or Intel | [`Seshicator-macOS.dmg`](https://github.com/Zackyy1/seshicator/releases/latest/download/Seshicator-macOS.dmg) |
| Windows 10 or 11, 64-bit | [`Seshicator-Windows.exe`](https://github.com/Zackyy1/seshicator/releases/latest/download/Seshicator-Windows.exe) |

**Mac:** open the `.dmg`, drag Seshicator to Applications and open it from there. The app isn't notarised by Apple, so
macOS blocks the first launch: go to System Settings → Privacy & Security and click **Open Anyway**.

**Windows:** run the `.exe`. It installs itself for your user (no admin rights) and starts; you can then delete the
download. The app isn't code-signed, so SmartScreen may warn: click **More info → Run anyway**.

On first launch it adds its hooks and status line to `~/.claude/settings.json`, after saving a backup next to it.
It starts at login; change that under Settings… in the menu bar (Mac) or tray (Windows) icon. To update, install the
newer download the same way.

### Usage rings stay empty?

They fill in from Claude Code's status line after a session's first reply. If you already have your own status line,
Seshicator leaves it alone, so pass its input on. In a shell script, for example:

```sh
input=$(cat)
printf '%s' "$input" | ~/.seshicator/bin/seshicator-hook statusline >/dev/null
```

### Uninstall

**Windows:** Settings → Apps → Installed apps → Seshicator → Uninstall.

**Mac:** quit Seshicator, run this in Terminal, then move the app to the Trash:

```sh
~/.seshicator/bin/seshicator-hook uninstall && rm -rf ~/.seshicator
```

## Focus

Start a focus from the hover strip when keeping Claude busy is the job. While it runs, the island's
edge is tinted orange and, whenever Claude has been waiting on you for a full interval (a session finished
or asked something, or nothing is busy), it pulses orange and optionally plays a sound. Interval and sound
live in Settings… The expanded panel shows how much of the focus Claude spent busy, turns finished,
average hand-back time and nudges.

The 5h forecast uses the focus's own pace once it's 5 minutes old, otherwise the window's average pace.
The weekly forecast always uses the window average (a short burst extrapolated over days assumes no sleep).

<img src="assets/expanded.png" width="640" alt="The expanded panel: focus card, sessions with recent steps, and usage bars with forecasts">

## How it stays in sync

| Source | Gives |
|---|---|
| Claude Code hooks → `seshicator-hook event` → Unix socket (Mac) or named pipe (Windows) | Real-time prompt / tool / stop / permission / subagent events |
| Claude Code statusline → `seshicator-hook statusline` | `rate_limits` (5h + 7d used %, reset times) |
| `~/.claude/sessions/<pid>.json` (polled every 1.5 s) | Which sessions are alive; catches Esc-interrupts that emit no hook |

The hook binary trims payloads in-process (no file contents leave it), never prints on hook calls,
and exits silently in ~10 ms when the app isn't running.

## Building from source

| Folder | Contents |
|---|---|
| `macos/` | Mac app (Swift, SwiftUI) |
| `windows/` | Windows app (C#, WPF) |
| `assets/` | Icon, its generator (`make-icons.py`) and README images |
| `marketing/` | Promo video material |

**Mac:**

```sh
./macos/scripts/test.sh          # unit tests (works with Command Line Tools only)
./macos/scripts/build-app.sh     # macos/build/Seshicator.app
./macos/scripts/install.sh       # build, install app + hooks and launch
./macos/scripts/uninstall.sh     # remove hooks, app, preferences and ~/.seshicator
```

To tweak the views, `open macos/Package.swift`, pick the `SeshicatorKit` scheme, open `Views/Previews.swift` and show the
canvas. Sizes live in `Layout` (`Panel/NotchGeometry.swift`), colours and fonts in `Views/Theme.swift`.
In `macos/`, a debug build renders each state to PNG: `$(swift build --show-bin-path)/Seshicator --snapshot <dir>`.

**Windows** (uses the compiler that ships with Windows, nothing to install first):

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1       # windows\build\Seshicator.exe, runs the tests
powershell -ExecutionPolicy Bypass -File windows\install.ps1     # build, install app + hooks and launch
```

`windows/Core.cs` mirrors `macos/Sources/SeshicatorCore`; change behaviour in both. Differences: a named pipe replaces the
Unix socket, nudges use Windows' own sounds, and a session's process start time is checked as well as its PID, because
Windows reuses PIDs quickly. `Seshicator.exe --snapshot <dir>` renders each state to PNG.

The latest raw statusline / notification payloads are kept in `~/.seshicator/debug/`.

## Releasing

Set the new version in `macos/Resources/Info.plist` and `windows/App.cs`, commit, then push a matching tag:

```sh
git tag v0.1.0 && git push origin v0.1.0
```

`.github/workflows/release.yml` builds and tests both apps and publishes them. It stops if the tag and versions differ.

## License

[MIT](LICENSE)

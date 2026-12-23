# Seshicator

A notch "dynamic island" for macOS that mirrors every running Claude Code terminal session.

- **Collapsed:** status (working / needs input / done / idle) and 5-hour + weekly usage rings. While
  subagents run, each side grows one slot; the left shows how many are running.
- **Hover:** full activity line, session name, time in the current state and current step, subagent count,
  a usage forecast ("5h limit at 15:42 · in 1h 12m" or "5h ≈ 64% at reset"), and focus controls.
- **Click:** a focus card, all sessions with their last prompt and recent steps, usage bars with forecasts, quit button.
- **Finish pulse:** green hairline when a turn ends; amber when Claude asks you something (permission
  prompts, `AskUserQuestion`, plan approval).

## Focus

Start a focus from the hover strip when keeping Claude busy is the job. While it runs, the island's
edge is tinted orange and, whenever Claude has been waiting on you for a full interval (a session finished
or asked something, or nothing is busy), it pulses orange and optionally plays a sound. Interval and sound
live in Settings… The expanded panel shows how much of the focus Claude spent busy, turns finished,
average hand-back time and nudges.

The 5h forecast uses the focus's own pace once it's 5 minutes old, otherwise the window's average pace.
The weekly forecast always uses the window average (a short burst extrapolated over days assumes no sleep).

Runs at login (on by default; toggle in the menu bar icon → Settings…). Quit from the same menu.

## How it stays in sync

| Source | Gives |
|---|---|
| Claude Code hooks → `seshicator-hook event` → Unix socket | Real-time prompt / tool / stop / permission / subagent events |
| Claude Code statusline → `seshicator-hook statusline` | `rate_limits` (5h + 7d used %, reset times) |
| `~/.claude/sessions/<pid>.json` (polled every 1.5 s) | Which sessions are alive; catches Esc-interrupts that emit no hook |

The hook binary trims payloads in-process (no file contents leave it), never prints on hook calls,
and exits silently in ~10 ms when the app isn't running.

## Commands

```sh
./scripts/test.sh          # unit tests (works with Command Line Tools only)
./scripts/build-app.sh     # build/seshicator.app
./scripts/install.sh       # install app + hooks (backs up ~/.claude/settings.json) and launch
./scripts/uninstall.sh     # remove hooks, app and ~/.seshicator
```

Debug builds render each state to PNG: `$(swift build --show-bin-path)/seshicator --snapshot <dir>`.
The latest raw statusline / notification payloads are kept in `~/.seshicator/debug/`.

## Windows

`windows/` is a native port (C# / WPF) with the same island, hooks, focus and settings. It sits at the top centre of
the main display, with a tray icon in place of the menu bar item. Nothing to install first: it builds with the
compiler that ships in Windows 10/11.

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1       # build\windows\*.exe, runs the tests
powershell -ExecutionPolicy Bypass -File windows\install.ps1     # install app + hooks (backs up settings.json) and launch
powershell -ExecutionPolicy Bypass -File windows\uninstall.ps1   # remove hooks, app, preferences and ~\.seshicator
```

`windows/Core.cs` mirrors `Sources/SeshicatorCore`; change behaviour in both. Differences: a named pipe replaces the
Unix socket, nudges use Windows' own sounds, and a session's process start time is checked as well as its PID, because
Windows reuses PIDs quickly. `Seshicator.exe --snapshot <dir>` renders each state to PNG.

## Tweaking in Xcode

`open Package.swift`, pick the `SeshicatorKit` scheme, open `Views/Previews.swift` and show the canvas.
Sizes live in `Layout` (`Panel/NotchGeometry.swift`), colours and fonts in `Views/Theme.swift`.

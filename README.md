# Claudicator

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
| Claude Code hooks → `claudicator-hook event` → Unix socket | Real-time prompt / tool / stop / permission / subagent events |
| Claude Code statusline → `claudicator-hook statusline` | `rate_limits` (5h + 7d used %, reset times) |
| `~/.claude/sessions/<pid>.json` (polled every 1.5 s) | Which sessions are alive; catches Esc-interrupts that emit no hook |

The hook binary trims payloads in-process (no file contents leave it), never prints on hook calls,
and exits silently in ~10 ms when the app isn't running.

## Commands

```sh
./scripts/test.sh          # unit tests (works with Command Line Tools only)
./scripts/build-app.sh     # build/Claudicator.app
./scripts/install.sh       # install app + hooks (backs up ~/.claude/settings.json) and launch
./scripts/uninstall.sh     # remove hooks, app and ~/.claudicator
```

Debug builds render each state to PNG: `$(swift build --show-bin-path)/Claudicator --snapshot <dir>`.
The latest raw statusline / notification payloads are kept in `~/.claudicator/debug/`.

## Tweaking in Xcode

`open Package.swift`, pick the `ClaudicatorKit` scheme, open `Views/Previews.swift` and show the canvas.
Sizes live in `Layout` (`Panel/NotchGeometry.swift`), colours and fonts in `Views/Theme.swift`.

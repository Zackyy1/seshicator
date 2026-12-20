import ClaudicatorCore
import Foundation

// Invoked by Claude Code:
//   claudicator-hook event        (hook; payload on stdin; must print nothing, always exit 0)
//   claudicator-hook statusline   (statusline; payload on stdin; prints the status line)
//   claudicator-hook install | uninstall

let command = CommandLine.arguments.dropFirst().first ?? ""

switch command {
case "event":
    let input = FileHandle.standardInput.readDataToEndOfFile()
    if let event = HookEventParser.parse(input, now: Date()) {
        if event.kind == .notification { DebugDump.write(input, name: "notification.json") }
        SocketClient.send(WireCodec.encode(.hook(event)))
    }
    exit(0)

case "statusline":
    let input = FileHandle.standardInput.readDataToEndOfFile()
    DebugDump.write(input, name: "statusline.json")
    guard let parsed = StatuslineParser.parse(input, now: Date()) else {
        print("Claude")
        exit(0)
    }
    if let usage = parsed.usage { SocketClient.send(WireCodec.encode(.usage(usage))) }
    print(StatuslineParser.render(parsed))
    exit(0)

case "install":
    exit(Installer.run(install: true))

case "uninstall":
    exit(Installer.run(install: false))

default:
    FileHandle.standardError.write(Data("usage: claudicator-hook event|statusline|install|uninstall\n".utf8))
    exit(64)
}

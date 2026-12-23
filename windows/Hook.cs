// Tiny CLI invoked by Claude Code hooks + statusline; forwards events to the app.
//   seshicator-hook event        (hook; payload on stdin; must print nothing, always exit 0)
//   seshicator-hook statusline   (statusline; payload on stdin; prints the status line)
//   seshicator-hook install | uninstall
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Pipes;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;

namespace Seshicator
{
    static class Hook
    {
        static int Main(string[] args)
        {
            switch (args.Length > 0 ? args[0] : "")
            {
                case "event":
                    // Claude Code must never be slowed down or shown errors because of the widget.
                    try { Event(ReadInput()); } catch (Exception) { }
                    return 0;
                case "statusline":
                    var line = "Claude";
                    try { line = StatusLine(ReadInput()); } catch (Exception) { }
                    var bytes = Encoding.UTF8.GetBytes(line + "\n");
                    Console.OpenStandardOutput().Write(bytes, 0, bytes.Length);
                    return 0;
                case "install": return Edit(true);
                case "uninstall": return Edit(false);
                default:
                    Console.Error.WriteLine("usage: seshicator-hook event|statusline|install|uninstall");
                    return 64;
            }
        }

        static string ReadInput()
        {
            using (var reader = new StreamReader(Console.OpenStandardInput(), Encoding.UTF8)) return reader.ReadToEnd();
        }

        static void Event(string input)
        {
            var e = HookEvent.Parse(input, DateTime.UtcNow);
            if (e == null) return;
            Send("hook", e.ToJson());
            if (e.Kind == EventKind.Notification) DebugDump("notification.json", input);
        }

        static string StatusLine(string input)
        {
            var parsed = Statusline.Parse(input, DateTime.UtcNow);
            if (parsed != null && parsed.Usage != null) Send("usage", parsed.Usage.ToJson());
            DebugDump("statusline.json", input);
            return parsed == null ? "Claude" : parsed.Render();
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool WaitNamedPipe(string name, int timeoutMs);

        /// Fire-and-forget. WaitNamedPipe fails at once when the app isn't running; Connect alone would spin.
        static void Send(string type, Dictionary<string, object> body)
        {
            if (!WaitNamedPipe(@"\\.\pipe\" + Paths.Pipe, 500)) return;
            using (var pipe = new NamedPipeClientStream(".", Paths.Pipe, PipeDirection.Out))
            {
                try { pipe.Connect(500); }
                catch (TimeoutException) { return; }
                catch (IOException) { return; }
                var bytes = Encoding.UTF8.GetBytes(Json.Write(new Dictionary<string, object> { { type, body } }));
                pipe.Write(bytes, 0, bytes.Length);
            }
        }

        /// Keeps the latest raw payload of a kind, to check field names against real Claude Code output.
        static void DebugDump(string name, string input)
        {
            Directory.CreateDirectory(Paths.Debug);
            try { Paths.WriteAtomic(Path.Combine(Paths.Debug, name), input); } catch (IOException) { }
        }

        /// Edits ~/.claude/settings.json in place, after writing a timestamped backup next to it.
        static int Edit(bool install)
        {
            var path = Paths.ClaudeSettings;
            try
            {
                var original = File.Exists(path) ? File.ReadAllText(path) : "{}";
                var settings = Json.Parse(original);
                if (settings == null) return Fail(path + " is not a JSON object; not touching it.");
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                var backup = path + ".seshicator-backup-" + (long)Json.Epoch(DateTime.UtcNow);
                File.WriteAllText(backup, original);
                Console.WriteLine("Backup: " + backup);

                var exe = Assembly.GetExecutingAssembly().Location;
                var updated = install ? SettingsInstaller.Install(settings, exe) : SettingsInstaller.Uninstall(settings);
                Paths.WriteAtomic(path, Json.Write(updated) + "\n");
                Console.WriteLine((install ? "Installed Seshicator hooks into " : "Removed Seshicator hooks from ") + path);
                if (install && !SettingsInstaller.OwnsStatusline(updated))
                    Console.WriteLine("Note: you already have a statusLine; left it alone. Usage % will not update until it also pipes its input to:\n  "
                        + exe + " statusline");
                return 0;
            }
            catch (IOException e) { return Fail("Could not update " + path + ": " + e.Message); }
            catch (UnauthorizedAccessException e) { return Fail("Could not update " + path + ": " + e.Message); }
        }

        static int Fail(string message)
        {
            Console.Error.WriteLine("seshicator-hook: " + message);
            return 1;
        }
    }
}

// Seshicator.exe is its own installer: started from anywhere but ~\.seshicator\bin it installs (or updates) itself
// there and starts that copy. `Seshicator.exe --uninstall` (also behind Windows' Installed apps list) reverses it.
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Windows;
using Microsoft.Win32;

namespace Seshicator
{
    static class Setup
    {
        static readonly string Bin = Path.Combine(Paths.Data, "bin");
        static readonly string InstalledExe = Path.Combine(Bin, "Seshicator.exe");
        static readonly string HookExe = Path.Combine(Bin, "seshicator-hook.exe");
        static readonly string Shortcut = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Seshicator.lnk");
        const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Seshicator";

        static string ThisExe { get { return Assembly.GetExecutingAssembly().Location; } }
        public static bool IsInstalledCopy { get { return string.Equals(ThisExe, InstalledExe, StringComparison.OrdinalIgnoreCase); } }

        public static int Install()
        {
            return Attempt("install", () =>
            {
                StopRunningApp();
                Directory.CreateDirectory(Bin);
                // Bytes, not File.Copy: a copy would keep the "downloaded from the internet" mark.
                Write(InstalledExe, File.ReadAllBytes(ThisExe));
                Write(HookExe, EmbeddedHook());
                RunHook("install");

                dynamic link = ((dynamic)Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"))).CreateShortcut(Shortcut);
                link.TargetPath = InstalledExe;
                link.Save();
                using (var key = Registry.CurrentUser.CreateSubKey(UninstallKey))
                {
                    key.SetValue("DisplayName", "Seshicator");
                    key.SetValue("DisplayVersion", Assembly.GetExecutingAssembly().GetName().Version.ToString(3));
                    key.SetValue("DisplayIcon", InstalledExe);
                    key.SetValue("Publisher", "Seshicator");
                    key.SetValue("InstallLocation", Bin);
                    key.SetValue("UninstallString", "\"" + InstalledExe + "\" --uninstall");
                    key.SetValue("NoModify", 1);
                    key.SetValue("NoRepair", 1);
                }
                Process.Start(new ProcessStartInfo(InstalledExe) { UseShellExecute = false, WorkingDirectory = Paths.Home });
            });
        }

        public static int Uninstall()
        {
            return Attempt("uninstall", () =>
            {
                // First, so that a failure leaves everything in place.
                if (File.Exists(HookExe)) RunHook("uninstall");
                StopRunningApp();
                LaunchAtLogin.IsEnabled = false;
                Registry.CurrentUser.DeleteSubKeyTree(@"Software\Seshicator", false);
                Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false);
                File.Delete(Shortcut);
                // A running exe can't delete itself, so a shell does it once this process is gone.
                var remove = "/c \"for /l %i in (1,1,10) do @if exist \"" + Paths.Data + "\" (ping -n 2 127.0.0.1 >nul & rmdir /s /q \"" + Paths.Data + "\")\"";
                Process.Start(new ProcessStartInfo("cmd.exe", remove) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Paths.Home });
            });
        }

        static int Attempt(string what, Action action)
        {
            try { action(); return 0; }
            catch (Exception e)
            {
                MessageBox.Show("Could not " + what + " Seshicator.\n\n" + e.Message, "Seshicator", MessageBoxButton.OK, MessageBoxImage.Error);
                return 1;
            }
        }

        static void StopRunningApp()
        {
            var self = Process.GetCurrentProcess();
            foreach (var process in Process.GetProcessesByName("Seshicator").Where(p => p.Id != self.Id && p.SessionId == self.SessionId))
            {
                try { process.Kill(); process.WaitForExit(5000); }
                catch (InvalidOperationException) { } // Already gone.
            }
        }

        /// Windows can hold an exe for a moment after it exits, and Claude Code may be running the hook right now.
        static void Write(string path, byte[] bytes)
        {
            for (var attempt = 1; ; attempt++)
            {
                try { File.WriteAllBytes(path, bytes); return; }
                catch (Exception e)
                {
                    if (attempt == 20 || !(e is IOException || e is UnauthorizedAccessException)) throw;
                    Thread.Sleep(250);
                }
            }
        }

        static byte[] EmbeddedHook()
        {
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("seshicator-hook.exe"))
            using (var bytes = new MemoryStream())
            {
                stream.CopyTo(bytes);
                return bytes.ToArray();
            }
        }

        static void RunHook(string command)
        {
            var start = new ProcessStartInfo(HookExe, command) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardError = true };
            using (var hook = Process.Start(start))
            {
                var error = hook.StandardError.ReadToEnd();
                hook.WaitForExit();
                if (hook.ExitCode != 0) throw new InvalidOperationException(error);
            }
        }
    }
}

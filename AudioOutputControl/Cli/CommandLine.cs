using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using AudioOutputControl.Audio;

namespace AudioOutputControl.Cli
{
    /// <summary>
    /// Headless command-line mode, designed to be invoked from Stream Deck
    /// ("System: Open" action) or any launcher/hotkey tool.
    /// </summary>
    public static class CommandLine
    {
        [DllImport("kernel32.dll")]
        private static extern bool AttachConsole(int processId);

        public static int Run(string[] args)
        {
            AttachConsole(-1); // attach to parent console when launched from a terminal

            try
            {
                return Execute(args);
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("error: " + ex.Message);
                return 1;
            }
        }

        private static int Execute(string[] args)
        {
            var service = new AudioService();
            string command = args[0].ToLowerInvariant();

            switch (command)
            {
                case "list":
                    return CmdList(service);

                case "devices":
                    return CmdDevices(service);

                case "set-volume":
                    RequireArgs(args, 3, "set-volume <app> <0-100 | +n | -n>");
                    return CmdSetVolume(service, args[1], args[2]);

                case "mute":
                    RequireArgs(args, 2, "mute <app>");
                    return CmdMute(service, args[1], true);

                case "unmute":
                    RequireArgs(args, 2, "unmute <app>");
                    return CmdMute(service, args[1], false);

                case "toggle-mute":
                    RequireArgs(args, 2, "toggle-mute <app>");
                    return CmdToggleMute(service, args[1]);

                case "set-device":
                    RequireArgs(args, 3, "set-device <app> <device | default>");
                    return CmdSetDevice(service, args[1], args[2]);

                case "cycle-device":
                    RequireArgs(args, 2, "cycle-device <app>");
                    return CmdCycleDevice(service, args[1]);

                case "set-default-device":
                    RequireArgs(args, 2, "set-default-device <device>");
                    return CmdSetDefaultDevice(service, args[1]);

                case "set-master-volume":
                    RequireArgs(args, 2, "set-master-volume <0-100 | +n | -n>");
                    return CmdSetMasterVolume(service, args[1]);

                case "help":
                case "-h":
                case "--help":
                case "/?":
                    PrintHelp();
                    return 0;

                default:
                    Console.Error.WriteLine("unknown command: " + command);
                    PrintHelp();
                    return 1;
            }
        }

        private static void PrintHelp()
        {
            Console.WriteLine(@"AudioOutputControl CLI (Stream Deck friendly)

usage:
  AudioOutputControl.exe                              launch the GUI
  AudioOutputControl.exe list                         list audio apps (volume/mute/device)
  AudioOutputControl.exe devices                      list output devices
  AudioOutputControl.exe set-volume <app> <v>         v = 0-100, +n or -n (relative)
  AudioOutputControl.exe mute|unmute|toggle-mute <app>
  AudioOutputControl.exe set-device <app> <device>    route app to device (name substring)
  AudioOutputControl.exe set-device <app> default     reset app to system default device
  AudioOutputControl.exe cycle-device <app>           cycle app: default -> dev1 -> dev2 -> ...
  AudioOutputControl.exe set-default-device <device>  change the system default device
  AudioOutputControl.exe set-master-volume <v>        default device volume, 0-100 / +n / -n

<app> matches the process name or window title, case-insensitive substring
(e.g. ""chrome"", ""StreetFighter6"", ""spotify"").");
        }

        private static void RequireArgs(string[] args, int count, string usage)
        {
            if (args.Length < count)
            {
                throw new ArgumentException("usage: AudioOutputControl.exe " + usage);
            }
        }

        // ---- commands ----

        private static int CmdList(AudioService service)
        {
            var devices = service.GetRenderDevices();
            foreach (var app in service.GetAudioApps())
            {
                string device = app.RoutedDeviceId == null
                    ? "(default)"
                    : devices.FirstOrDefault(d => Eq(d.Id, app.RoutedDeviceId))?.Name ?? app.RoutedDeviceId;
                Console.WriteLine("{0,-28} vol={1,3}%  mute={2,-5} device={3}  pids=[{4}]",
                    app.ProcessName,
                    (int)Math.Round(app.Volume * 100),
                    app.IsMuted ? "yes" : "no",
                    device,
                    string.Join(",", app.Pids));
            }
            return 0;
        }

        private static int CmdDevices(AudioService service)
        {
            foreach (var d in service.GetRenderDevices())
            {
                Console.WriteLine("{0} {1}", d.IsDefault ? "*" : " ", d.Name);
            }
            return 0;
        }

        private static int CmdSetVolume(AudioService service, string appQuery, string volumeArg)
        {
            var app = FindApp(service, appQuery);
            float target = ResolveVolume(volumeArg, app.Volume);
            service.SetAppVolume(app, target);
            Console.WriteLine("{0}: volume {1}%", app.ProcessName, (int)Math.Round(target * 100));
            return 0;
        }

        private static int CmdSetMasterVolume(AudioService service, string volumeArg)
        {
            float target = ResolveVolume(volumeArg, service.GetMasterVolume());
            service.SetMasterVolume(target);
            Console.WriteLine("master: volume {0}%", (int)Math.Round(target * 100));
            return 0;
        }

        private static float ResolveVolume(string arg, float current)
        {
            arg = arg.Trim();
            bool relative = arg.StartsWith("+") || arg.StartsWith("-");
            if (!float.TryParse(arg, NumberStyles.Float | NumberStyles.AllowLeadingSign,
                    CultureInfo.InvariantCulture, out float value))
            {
                throw new ArgumentException("invalid volume: " + arg);
            }
            float target = relative ? current * 100f + value : value;
            return Math.Max(0f, Math.Min(100f, target)) / 100f;
        }

        private static int CmdMute(AudioService service, string appQuery, bool mute)
        {
            var app = FindApp(service, appQuery);
            service.SetAppMute(app, mute);
            Console.WriteLine("{0}: {1}", app.ProcessName, mute ? "muted" : "unmuted");
            return 0;
        }

        private static int CmdToggleMute(AudioService service, string appQuery)
        {
            var app = FindApp(service, appQuery);
            service.SetAppMute(app, !app.IsMuted);
            Console.WriteLine("{0}: {1}", app.ProcessName, app.IsMuted ? "muted" : "unmuted");
            return 0;
        }

        private static int CmdSetDevice(AudioService service, string appQuery, string deviceQuery)
        {
            var app = FindApp(service, appQuery);
            if (deviceQuery.Equals("default", StringComparison.OrdinalIgnoreCase))
            {
                service.SetAppDevice(app, null);
                Console.WriteLine("{0}: device -> (system default)", app.ProcessName);
                return 0;
            }

            var device = FindDevice(service, deviceQuery);
            service.SetAppDevice(app, device.Id);
            Console.WriteLine("{0}: device -> {1}", app.ProcessName, device.Name);
            return 0;
        }

        private static int CmdCycleDevice(AudioService service, string appQuery)
        {
            var app = FindApp(service, appQuery);
            var devices = service.GetRenderDevices();

            // Cycle order: system default -> device 1 -> device 2 -> ... -> system default
            var ids = new List<string> { null };
            ids.AddRange(devices.Select(d => d.Id));

            int index = ids.FindIndex(id => Eq(id, app.RoutedDeviceId));
            string next = ids[(index < 0 ? 0 : index + 1) % ids.Count];

            service.SetAppDevice(app, next);
            string name = next == null
                ? "(system default)"
                : devices.First(d => Eq(d.Id, next)).Name;
            Console.WriteLine("{0}: device -> {1}", app.ProcessName, name);
            return 0;
        }

        private static int CmdSetDefaultDevice(AudioService service, string deviceQuery)
        {
            var device = FindDevice(service, deviceQuery);
            service.SetDefaultRenderDevice(device.Id);
            Console.WriteLine("default device -> {0}", device.Name);
            return 0;
        }

        // ---- lookup helpers ----

        private static bool Eq(string a, string b)
        {
            return string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
        }

        private static AppAudio FindApp(AudioService service, string query)
        {
            var apps = service.GetAudioApps();

            var exact = apps.FirstOrDefault(a =>
                a.ProcessName.Equals(query, StringComparison.OrdinalIgnoreCase));
            if (exact != null)
            {
                return exact;
            }

            var matches = apps.Where(a =>
                a.ProcessName.IndexOf(query, StringComparison.OrdinalIgnoreCase) >= 0 ||
                (a.DisplayName != null && a.DisplayName.IndexOf(query, StringComparison.OrdinalIgnoreCase) >= 0))
                .ToList();

            if (matches.Count == 0)
            {
                throw new ArgumentException(string.Format(
                    "no audio app matches '{0}'. Currently active: {1}",
                    query, string.Join(", ", apps.Select(a => a.ProcessName))));
            }
            if (matches.Count > 1)
            {
                Console.Error.WriteLine("note: multiple matches ({0}), using '{1}'",
                    string.Join(", ", matches.Select(a => a.ProcessName)), matches[0].ProcessName);
            }
            return matches[0];
        }

        private static AudioDevice FindDevice(AudioService service, string query)
        {
            var devices = service.GetRenderDevices();

            var exact = devices.FirstOrDefault(d => d.Name.Equals(query, StringComparison.OrdinalIgnoreCase));
            if (exact != null)
            {
                return exact;
            }

            var matches = devices.Where(d =>
                d.Name.IndexOf(query, StringComparison.OrdinalIgnoreCase) >= 0).ToList();

            if (matches.Count == 0)
            {
                throw new ArgumentException(string.Format(
                    "no output device matches '{0}'. Available: {1}",
                    query, string.Join(", ", devices.Select(d => d.Name))));
            }
            if (matches.Count > 1)
            {
                Console.Error.WriteLine("note: multiple matches ({0}), using '{1}'",
                    string.Join(", ", matches.Select(d => d.Name)), matches[0].Name);
            }
            return matches[0];
        }
    }
}

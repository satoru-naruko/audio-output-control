using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;

namespace AudioOutputControl.Audio
{
    public class AudioDevice
    {
        public string Id { get; set; }
        public string Name { get; set; }
        public bool IsDefault { get; set; }
    }

    public class SessionHandle
    {
        public ISimpleAudioVolume Volume { get; set; }
        public AudioSessionState State { get; set; }
        public string DeviceId { get; set; }
    }

    /// <summary>One audio-producing application (all its processes and sessions grouped).</summary>
    public class AppAudio
    {
        public string Key { get; set; }              // lower-case process name, or "#system"
        public string ProcessName { get; set; }
        public string DisplayName { get; set; }
        public string ExePath { get; set; }
        public bool IsSystemSounds { get; set; }
        public List<int> Pids { get; } = new List<int>();
        public List<SessionHandle> Sessions { get; } = new List<SessionHandle>();

        public float Volume { get; set; }            // 0..1 (max over sessions)
        public bool IsMuted { get; set; }            // true when every session is muted
        public string RoutedDeviceId { get; set; }   // null = system default
    }

    public class AudioService
    {
        private const uint ClsCtxAll = 0x17;
        private static readonly Guid IidAudioSessionManager2 = typeof(IAudioSessionManager2).GUID;
        private static readonly Guid IidAudioEndpointVolume = typeof(IAudioEndpointVolume).GUID;

        private readonly IMMDeviceEnumerator _enumerator;
        private readonly AudioPolicyConfigService _policyConfig = new AudioPolicyConfigService();

        public AudioPolicyConfigService PolicyConfig => _policyConfig;

        public AudioService()
        {
            _enumerator = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
        }

        // ---- Devices ----

        public List<AudioDevice> GetRenderDevices()
        {
            var result = new List<AudioDevice>();
            string defaultId = GetDefaultRenderDeviceId();

            Marshal.ThrowExceptionForHR(_enumerator.EnumAudioEndpoints(
                EDataFlow.eRender, DeviceState.Active, out IMMDeviceCollection collection));
            Marshal.ThrowExceptionForHR(collection.GetCount(out uint count));

            for (uint i = 0; i < count; i++)
            {
                if (collection.Item(i, out IMMDevice device) != 0)
                {
                    continue;
                }
                if (device.GetId(out string id) != 0)
                {
                    continue;
                }
                result.Add(new AudioDevice
                {
                    Id = id,
                    Name = GetDeviceFriendlyName(device) ?? id,
                    IsDefault = string.Equals(id, defaultId, StringComparison.OrdinalIgnoreCase),
                });
            }

            return result.OrderBy(d => d.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
        }

        public string GetDefaultRenderDeviceId()
        {
            if (_enumerator.GetDefaultAudioEndpoint(EDataFlow.eRender, ERole.eMultimedia, out IMMDevice device) != 0)
            {
                return null;
            }
            return device.GetId(out string id) == 0 ? id : null;
        }

        public void SetDefaultRenderDevice(string deviceId)
        {
            var policy = (IPolicyConfig)new PolicyConfigClientCom();
            Marshal.ThrowExceptionForHR(policy.SetDefaultEndpoint(deviceId, ERole.eConsole));
            Marshal.ThrowExceptionForHR(policy.SetDefaultEndpoint(deviceId, ERole.eMultimedia));
            Marshal.ThrowExceptionForHR(policy.SetDefaultEndpoint(deviceId, ERole.eCommunications));
        }

        private static string GetDeviceFriendlyName(IMMDevice device)
        {
            const uint StgmRead = 0;
            if (device.OpenPropertyStore(StgmRead, out IPropertyStore store) != 0)
            {
                return null;
            }
            var key = PropertyKey.DeviceFriendlyName;
            if (store.GetValue(ref key, out PropVariant value) != 0)
            {
                return null;
            }
            try
            {
                return value.GetLpwstr();
            }
            finally
            {
                NativeMethods.PropVariantClear(ref value);
            }
        }

        // ---- Master (default device) volume ----

        private IAudioEndpointVolume GetEndpointVolume(string deviceId)
        {
            IMMDevice device;
            if (deviceId == null)
            {
                Marshal.ThrowExceptionForHR(_enumerator.GetDefaultAudioEndpoint(EDataFlow.eRender, ERole.eMultimedia, out device));
            }
            else
            {
                Marshal.ThrowExceptionForHR(_enumerator.GetDevice(deviceId, out device));
            }
            Guid iid = IidAudioEndpointVolume;
            Marshal.ThrowExceptionForHR(device.Activate(ref iid, ClsCtxAll, IntPtr.Zero, out object obj));
            return (IAudioEndpointVolume)obj;
        }

        public float GetMasterVolume()
        {
            var vol = GetEndpointVolume(null);
            Marshal.ThrowExceptionForHR(vol.GetMasterVolumeLevelScalar(out float level));
            return level;
        }

        public void SetMasterVolume(float level)
        {
            var vol = GetEndpointVolume(null);
            Guid ctx = Guid.Empty;
            Marshal.ThrowExceptionForHR(vol.SetMasterVolumeLevelScalar(Clamp01(level), ref ctx));
        }

        public bool GetMasterMute()
        {
            var vol = GetEndpointVolume(null);
            Marshal.ThrowExceptionForHR(vol.GetMute(out bool mute));
            return mute;
        }

        public void SetMasterMute(bool mute)
        {
            var vol = GetEndpointVolume(null);
            Guid ctx = Guid.Empty;
            Marshal.ThrowExceptionForHR(vol.SetMute(mute, ref ctx));
        }

        // ---- Per-app sessions ----

        public List<AppAudio> GetAudioApps()
        {
            var groups = new Dictionary<string, AppAudio>(StringComparer.OrdinalIgnoreCase);

            Marshal.ThrowExceptionForHR(_enumerator.EnumAudioEndpoints(
                EDataFlow.eRender, DeviceState.Active, out IMMDeviceCollection collection));
            Marshal.ThrowExceptionForHR(collection.GetCount(out uint deviceCount));

            for (uint i = 0; i < deviceCount; i++)
            {
                if (collection.Item(i, out IMMDevice device) != 0)
                {
                    continue;
                }
                if (device.GetId(out string deviceId) != 0)
                {
                    continue;
                }

                Guid iid = IidAudioSessionManager2;
                if (device.Activate(ref iid, ClsCtxAll, IntPtr.Zero, out object managerObj) != 0)
                {
                    continue;
                }
                var manager = (IAudioSessionManager2)managerObj;
                if (manager.GetSessionEnumerator(out IAudioSessionEnumerator sessions) != 0)
                {
                    continue;
                }
                sessions.GetCount(out int sessionCount);

                for (int s = 0; s < sessionCount; s++)
                {
                    if (sessions.GetSession(s, out IAudioSessionControl2 session) != 0)
                    {
                        continue;
                    }
                    try
                    {
                        CollectSession(groups, session, deviceId);
                    }
                    catch (Exception ex)
                    {
                        Debug.WriteLine("session skipped: " + ex.Message);
                    }
                }
            }

            // Finalize aggregates and current routing.
            foreach (var app in groups.Values)
            {
                float maxVol = 0f;
                bool allMuted = app.Sessions.Count > 0;
                foreach (var handle in app.Sessions)
                {
                    if (handle.Volume.GetMasterVolume(out float v) == 0)
                    {
                        maxVol = Math.Max(maxVol, v);
                    }
                    if (handle.Volume.GetMute(out bool m) == 0 && !m)
                    {
                        allMuted = false;
                    }
                }
                app.Volume = maxVol;
                app.IsMuted = allMuted;

                if (app.Pids.Count > 0)
                {
                    try
                    {
                        app.RoutedDeviceId = _policyConfig.GetPersistedDefaultEndpoint(app.Pids[0]);
                    }
                    catch
                    {
                        app.RoutedDeviceId = null;
                    }
                }
            }

            return groups.Values
                .OrderBy(a => a.IsSystemSounds ? 1 : 0)
                .ThenBy(a => a.DisplayName, StringComparer.CurrentCultureIgnoreCase)
                .ToList();
        }

        private void CollectSession(Dictionary<string, AppAudio> groups, IAudioSessionControl2 session, string deviceId)
        {
            if (session.GetState(out AudioSessionState state) != 0 || state == AudioSessionState.Expired)
            {
                return;
            }

            bool isSystemSounds = session.IsSystemSoundsSession() == 0;

            int pid = 0;
            if (session.GetProcessId(out uint upid) == 0)
            {
                pid = (int)upid;
            }

            string key;
            string processName = null;
            string exePath = null;
            string displayName;

            if (isSystemSounds)
            {
                key = "#system";
                displayName = "システム音";
            }
            else
            {
                if (pid <= 0)
                {
                    return;
                }
                exePath = ProcessInfo.GetExecutablePath(pid);
                processName = exePath != null
                    ? Path.GetFileNameWithoutExtension(exePath)
                    : ProcessInfo.GetProcessName(pid);
                if (string.IsNullOrEmpty(processName))
                {
                    return;
                }
                key = processName.ToLowerInvariant();
                displayName = ProcessInfo.GetFriendlyName(exePath) ?? processName;
            }

            if (!groups.TryGetValue(key, out AppAudio app))
            {
                app = new AppAudio
                {
                    Key = key,
                    ProcessName = processName ?? "System",
                    DisplayName = displayName,
                    ExePath = exePath,
                    IsSystemSounds = isSystemSounds,
                };
                groups[key] = app;
            }

            if (pid > 0 && !app.Pids.Contains(pid))
            {
                app.Pids.Add(pid);
            }

            var volume = session as ISimpleAudioVolume;
            if (volume != null)
            {
                app.Sessions.Add(new SessionHandle
                {
                    Volume = volume,
                    State = state,
                    DeviceId = deviceId,
                });
            }
        }

        // ---- Operations on an app group ----

        public void SetAppVolume(AppAudio app, float level)
        {
            level = Clamp01(level);
            Guid ctx = Guid.Empty;
            foreach (var handle in app.Sessions)
            {
                handle.Volume.SetMasterVolume(level, ref ctx);
            }
            app.Volume = level;
        }

        public void SetAppMute(AppAudio app, bool mute)
        {
            Guid ctx = Guid.Empty;
            foreach (var handle in app.Sessions)
            {
                handle.Volume.SetMute(mute, ref ctx);
            }
            app.IsMuted = mute;
        }

        /// <summary>Route every process of the app to the device (null = follow system default).</summary>
        public void SetAppDevice(AppAudio app, string deviceId)
        {
            foreach (int pid in app.Pids)
            {
                _policyConfig.SetPersistedDefaultEndpoint(pid, deviceId);
            }
            app.RoutedDeviceId = deviceId;
        }

        private static float Clamp01(float v)
        {
            if (v < 0f) return 0f;
            if (v > 1f) return 1f;
            return v;
        }
    }

    internal static class ProcessInfo
    {
        private const int ProcessQueryLimitedInformation = 0x1000;

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(int access, bool inheritHandle, int processId);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder exeName, ref int size);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        public static string GetExecutablePath(int pid)
        {
            IntPtr handle = OpenProcess(ProcessQueryLimitedInformation, false, pid);
            if (handle == IntPtr.Zero)
            {
                return null;
            }
            try
            {
                var buffer = new StringBuilder(1024);
                int size = buffer.Capacity;
                return QueryFullProcessImageName(handle, 0, buffer, ref size) ? buffer.ToString() : null;
            }
            finally
            {
                CloseHandle(handle);
            }
        }

        public static string GetProcessName(int pid)
        {
            try
            {
                using (var p = Process.GetProcessById(pid))
                {
                    return p.ProcessName;
                }
            }
            catch
            {
                return null;
            }
        }

        public static string GetFriendlyName(string exePath)
        {
            if (string.IsNullOrEmpty(exePath))
            {
                return null;
            }
            try
            {
                string description = FileVersionInfo.GetVersionInfo(exePath).FileDescription;
                return string.IsNullOrWhiteSpace(description) ? null : description.Trim();
            }
            catch
            {
                return null;
            }
        }
    }
}

using System;
using System.Runtime.InteropServices;

namespace AudioOutputControl.Audio
{
    // Per-app default endpoint routing.
    //
    // Uses the same internal WinRT class ("Windows.Media.Internal.AudioPolicyConfig")
    // that the Windows Settings page "App volume and device preferences" uses.
    // The factory interface IID changed in Windows 11 21H2, so both variants are tried.
    // This is the approach proven by EarTrumpet (Microsoft Store app).

    [ComImport]
    [Guid("ab3d4648-e242-459f-b02f-541c70306324")] // Windows 11 21H2+
    [InterfaceType(ComInterfaceType.InterfaceIsIInspectable)]
    public interface IAudioPolicyConfigFactoryWin11
    {
        [PreserveSig] int Unused_add_CtxVolumeChange();
        [PreserveSig] int Unused_remove_CtxVolumeChanged();
        [PreserveSig] int Unused_add_RingerVibrateStateChanged();
        [PreserveSig] int Unused_remove_RingerVibrateStateChange();
        [PreserveSig] int Unused_SetVolumeGroupGainForId();
        [PreserveSig] int Unused_GetVolumeGroupGainForId();
        [PreserveSig] int Unused_GetActiveVolumeGroupForEndpointId();
        [PreserveSig] int Unused_GetVolumeGroupsForEndpoint();
        [PreserveSig] int Unused_GetCurrentVolumeContext();
        [PreserveSig] int Unused_SetVolumeGroupMuteForId();
        [PreserveSig] int Unused_GetVolumeGroupMuteForId();
        [PreserveSig] int Unused_SetRingerVibrateState();
        [PreserveSig] int Unused_GetRingerVibrateState();
        [PreserveSig] int Unused_SetPreferredChatApplication();
        [PreserveSig] int Unused_ResetPreferredChatApplication();
        [PreserveSig] int Unused_GetPreferredChatApplication();
        [PreserveSig] int Unused_GetCurrentChatApplications();
        [PreserveSig] int Unused_add_ChatContextChanged();
        [PreserveSig] int Unused_remove_ChatContextChanged();

        [PreserveSig]
        int SetPersistedDefaultAudioEndpoint(uint processId, EDataFlow flow, ERole role, IntPtr deviceIdHString);

        [PreserveSig]
        int GetPersistedDefaultAudioEndpoint(uint processId, EDataFlow flow, ERole role, out IntPtr deviceIdHString);

        [PreserveSig]
        int ClearAllPersistedApplicationDefaultEndpoints();
    }

    [ComImport]
    [Guid("2a59116d-6c4f-45e0-a74f-707e3fef9258")] // Windows 10 1803 - Windows 11 21H1
    [InterfaceType(ComInterfaceType.InterfaceIsIInspectable)]
    public interface IAudioPolicyConfigFactoryWin10
    {
        [PreserveSig] int Unused_add_CtxVolumeChange();
        [PreserveSig] int Unused_remove_CtxVolumeChanged();
        [PreserveSig] int Unused_add_RingerVibrateStateChanged();
        [PreserveSig] int Unused_remove_RingerVibrateStateChange();
        [PreserveSig] int Unused_SetVolumeGroupGainForId();
        [PreserveSig] int Unused_GetVolumeGroupGainForId();
        [PreserveSig] int Unused_GetActiveVolumeGroupForEndpointId();
        [PreserveSig] int Unused_GetVolumeGroupsForEndpoint();
        [PreserveSig] int Unused_GetCurrentVolumeContext();
        [PreserveSig] int Unused_SetVolumeGroupMuteForId();
        [PreserveSig] int Unused_GetVolumeGroupMuteForId();
        [PreserveSig] int Unused_SetRingerVibrateState();
        [PreserveSig] int Unused_GetRingerVibrateState();
        [PreserveSig] int Unused_SetPreferredChatApplication();
        [PreserveSig] int Unused_ResetPreferredChatApplication();
        [PreserveSig] int Unused_GetPreferredChatApplication();
        [PreserveSig] int Unused_GetCurrentChatApplications();
        [PreserveSig] int Unused_add_ChatContextChanged();
        [PreserveSig] int Unused_remove_ChatContextChanged();

        [PreserveSig]
        int SetPersistedDefaultAudioEndpoint(uint processId, EDataFlow flow, ERole role, IntPtr deviceIdHString);

        [PreserveSig]
        int GetPersistedDefaultAudioEndpoint(uint processId, EDataFlow flow, ERole role, out IntPtr deviceIdHString);

        [PreserveSig]
        int ClearAllPersistedApplicationDefaultEndpoints();
    }

    public class AudioPolicyConfigService
    {
        private const string ActivatableClassName = "Windows.Media.Internal.AudioPolicyConfig";
        private const string MmDevApiToken = @"\\?\SWD#MMDEVAPI#";
        private const string DevInterfaceAudioRender = "#{e6327cad-dcec-4949-ae8a-991e976a79d2}";

        private IAudioPolicyConfigFactoryWin11 _factoryWin11;
        private IAudioPolicyConfigFactoryWin10 _factoryWin10;
        private bool _initialized;

        [DllImport("combase.dll", PreserveSig = true)]
        private static extern int RoGetActivationFactory(IntPtr activatableClassId, ref Guid iid, out IntPtr factory);

        [DllImport("combase.dll", PreserveSig = true)]
        private static extern int WindowsCreateString(
            [MarshalAs(UnmanagedType.LPWStr)] string sourceString, int length, out IntPtr hstring);

        [DllImport("combase.dll", PreserveSig = true)]
        private static extern int WindowsDeleteString(IntPtr hstring);

        [DllImport("combase.dll", PreserveSig = true)]
        private static extern IntPtr WindowsGetStringRawBuffer(IntPtr hstring, out int length);

        private void EnsureFactory()
        {
            if (_initialized)
            {
                return;
            }

            IntPtr classId = IntPtr.Zero;
            try
            {
                Marshal.ThrowExceptionForHR(WindowsCreateString(
                    ActivatableClassName, ActivatableClassName.Length, out classId));

                // Windows 11 21H2+ first, then downlevel.
                Guid iidWin11 = typeof(IAudioPolicyConfigFactoryWin11).GUID;
                if (RoGetActivationFactory(classId, ref iidWin11, out IntPtr factoryPtr) == 0)
                {
                    _factoryWin11 = (IAudioPolicyConfigFactoryWin11)Marshal.GetObjectForIUnknown(factoryPtr);
                    Marshal.Release(factoryPtr);
                }
                else
                {
                    Guid iidWin10 = typeof(IAudioPolicyConfigFactoryWin10).GUID;
                    Marshal.ThrowExceptionForHR(RoGetActivationFactory(classId, ref iidWin10, out factoryPtr));
                    _factoryWin10 = (IAudioPolicyConfigFactoryWin10)Marshal.GetObjectForIUnknown(factoryPtr);
                    Marshal.Release(factoryPtr);
                }
            }
            finally
            {
                if (classId != IntPtr.Zero)
                {
                    WindowsDeleteString(classId);
                }
            }

            _initialized = true;
        }

        /// <summary>
        /// Routes all future (and, for most apps, current) render streams of the process
        /// to the given MMDevice id. Pass null/empty to reset the app to the system default.
        /// </summary>
        public void SetPersistedDefaultEndpoint(int processId, string mmDeviceId)
        {
            EnsureFactory();

            IntPtr hstring = IntPtr.Zero;
            try
            {
                if (!string.IsNullOrEmpty(mmDeviceId))
                {
                    string packed = MmDevApiToken + mmDeviceId + DevInterfaceAudioRender;
                    Marshal.ThrowExceptionForHR(WindowsCreateString(packed, packed.Length, out hstring));
                }

                SetEndpoint((uint)processId, ERole.eMultimedia, hstring);
                SetEndpoint((uint)processId, ERole.eConsole, hstring);
            }
            finally
            {
                if (hstring != IntPtr.Zero)
                {
                    WindowsDeleteString(hstring);
                }
            }
        }

        private void SetEndpoint(uint pid, ERole role, IntPtr hstring)
        {
            int hr = _factoryWin11 != null
                ? _factoryWin11.SetPersistedDefaultAudioEndpoint(pid, EDataFlow.eRender, role, hstring)
                : _factoryWin10.SetPersistedDefaultAudioEndpoint(pid, EDataFlow.eRender, role, hstring);
            Marshal.ThrowExceptionForHR(hr);
        }

        /// <summary>
        /// Returns the MMDevice id the process is routed to, or null when it follows the system default.
        /// </summary>
        public string GetPersistedDefaultEndpoint(int processId)
        {
            EnsureFactory();

            IntPtr hstring;
            int hr = _factoryWin11 != null
                ? _factoryWin11.GetPersistedDefaultAudioEndpoint((uint)processId, EDataFlow.eRender, ERole.eMultimedia, out hstring)
                : _factoryWin10.GetPersistedDefaultAudioEndpoint((uint)processId, EDataFlow.eRender, ERole.eMultimedia, out hstring);
            if (hr != 0 || hstring == IntPtr.Zero)
            {
                return null;
            }

            try
            {
                IntPtr buffer = WindowsGetStringRawBuffer(hstring, out int length);
                string packed = length > 0 ? Marshal.PtrToStringUni(buffer, length) : null;
                return UnpackDeviceId(packed);
            }
            finally
            {
                WindowsDeleteString(hstring);
            }
        }

        private static string UnpackDeviceId(string packed)
        {
            if (string.IsNullOrEmpty(packed))
            {
                return null;
            }
            string id = packed;
            if (id.StartsWith(MmDevApiToken, StringComparison.OrdinalIgnoreCase))
            {
                id = id.Substring(MmDevApiToken.Length);
            }
            if (id.EndsWith(DevInterfaceAudioRender, StringComparison.OrdinalIgnoreCase))
            {
                id = id.Substring(0, id.Length - DevInterfaceAudioRender.Length);
            }
            return string.IsNullOrEmpty(id) ? null : id;
        }

        public void ClearAllPersistedEndpoints()
        {
            EnsureFactory();
            int hr = _factoryWin11 != null
                ? _factoryWin11.ClearAllPersistedApplicationDefaultEndpoints()
                : _factoryWin10.ClearAllPersistedApplicationDefaultEndpoints();
            Marshal.ThrowExceptionForHR(hr);
        }
    }
}

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using AudioOutputControl.Audio;

namespace AudioOutputControl
{
    public abstract class ViewModelBase : INotifyPropertyChanged
    {
        public event PropertyChangedEventHandler PropertyChanged;

        protected void Raise([CallerMemberName] string name = null)
        {
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
        }

        protected bool Set<T>(ref T field, T value, [CallerMemberName] string name = null)
        {
            if (EqualityComparer<T>.Default.Equals(field, value))
            {
                return false;
            }
            field = value;
            Raise(name);
            return true;
        }
    }

    /// <summary>An entry of the output-device dropdowns. Id == null means "system default".</summary>
    public class DeviceOption
    {
        public string Id { get; set; }
        public string Name { get; set; }
    }

    public class MainViewModel : ViewModelBase
    {
        private readonly AudioService _service = new AudioService();
        private readonly Settings _settings;
        private readonly HashSet<string> _pinnedKeys;
        private bool _syncing;

        public MainViewModel(Settings settings = null)
        {
            _settings = settings;
            _pinnedKeys = new HashSet<string>(
                settings?.PinnedApps ?? (IEnumerable<string>)new string[0],
                StringComparer.OrdinalIgnoreCase);
        }

        public ObservableCollection<AppRowViewModel> Apps { get; } = new ObservableCollection<AppRowViewModel>();

        /// <summary>What the widget shows: pinned apps only, or everything while nothing is pinned.</summary>
        public ObservableCollection<AppRowViewModel> WidgetApps { get; } = new ObservableCollection<AppRowViewModel>();

        /// <summary>Per-app dropdown options: [system default] + devices.</summary>
        public ObservableCollection<DeviceOption> RouteOptions { get; } = new ObservableCollection<DeviceOption>();

        /// <summary>Header dropdown options: devices only.</summary>
        public ObservableCollection<DeviceOption> DeviceOptions { get; } = new ObservableCollection<DeviceOption>();

        private DeviceOption _selectedDefaultDevice;
        public DeviceOption SelectedDefaultDevice
        {
            get => _selectedDefaultDevice;
            set
            {
                if (!Set(ref _selectedDefaultDevice, value) || _syncing || value == null)
                {
                    return;
                }
                Try(() => _service.SetDefaultRenderDevice(value.Id));
            }
        }

        private double _masterVolume;
        public double MasterVolume
        {
            get => _masterVolume;
            set
            {
                if (!Set(ref _masterVolume, value) || _syncing)
                {
                    return;
                }
                Try(() => _service.SetMasterVolume((float)(value / 100.0)));
            }
        }

        private bool _masterMuted;
        public bool MasterMuted
        {
            get => _masterMuted;
            set
            {
                if (!Set(ref _masterMuted, value) || _syncing)
                {
                    return;
                }
                Try(() => _service.SetMasterMute(value));
            }
        }

        private bool _hasNoApps;
        public bool HasNoApps
        {
            get => _hasNoApps;
            set => Set(ref _hasNoApps, value);
        }

        private bool _hasNoWidgetApps;
        public bool HasNoWidgetApps
        {
            get => _hasNoWidgetApps;
            set => Set(ref _hasNoWidgetApps, value);
        }

        public void ToggleMasterMute()
        {
            MasterMuted = !MasterMuted;
        }

        public void Refresh()
        {
            _syncing = true;
            try
            {
                RefreshDevices();
                RefreshApps();
            }
            catch (Exception ex)
            {
                Debug.WriteLine("refresh failed: " + ex);
            }
            finally
            {
                _syncing = false;
            }
        }

        private void RefreshDevices()
        {
            List<AudioDevice> devices = _service.GetRenderDevices();

            bool changed = DeviceOptions.Count != devices.Count ||
                           devices.Where((d, i) => !string.Equals(DeviceOptions[i].Id, d.Id, StringComparison.OrdinalIgnoreCase)
                                                   || DeviceOptions[i].Name != d.Name).Any();
            if (changed)
            {
                DeviceOptions.Clear();
                RouteOptions.Clear();
                RouteOptions.Add(new DeviceOption { Id = null, Name = "既定のデバイス" });
                foreach (var d in devices)
                {
                    var option = new DeviceOption { Id = d.Id, Name = d.Name };
                    DeviceOptions.Add(option);
                    RouteOptions.Add(option);
                }
            }

            string defaultId = _service.GetDefaultRenderDeviceId();
            var selected = DeviceOptions.FirstOrDefault(o =>
                string.Equals(o.Id, defaultId, StringComparison.OrdinalIgnoreCase));
            if (!ReferenceEquals(_selectedDefaultDevice, selected))
            {
                _selectedDefaultDevice = selected;
                Raise(nameof(SelectedDefaultDevice));
            }

            _masterVolume = Math.Round(_service.GetMasterVolume() * 100);
            Raise(nameof(MasterVolume));
            _masterMuted = _service.GetMasterMute();
            Raise(nameof(MasterMuted));
        }

        private void RefreshApps()
        {
            List<AppAudio> current = _service.GetAudioApps();
            var byKey = current.ToDictionary(a => a.Key, StringComparer.OrdinalIgnoreCase);

            // Remove rows for apps that disappeared.
            for (int i = Apps.Count - 1; i >= 0; i--)
            {
                if (!byKey.ContainsKey(Apps[i].Key))
                {
                    Apps.RemoveAt(i);
                }
            }

            foreach (var app in current)
            {
                var row = Apps.FirstOrDefault(r =>
                    string.Equals(r.Key, app.Key, StringComparison.OrdinalIgnoreCase));
                if (row == null)
                {
                    row = new AppRowViewModel(this, _service, app.Key,
                        _pinnedKeys.Contains(app.Key));
                    Apps.Add(row);
                }
                row.SyncFrom(app, RouteOptions);
            }

            HasNoApps = Apps.Count == 0;
            UpdateWidgetApps();
        }

        internal void OnPinChanged(string key, bool pinned)
        {
            if (pinned)
            {
                _pinnedKeys.Add(key);
            }
            else
            {
                _pinnedKeys.Remove(key);
            }
            if (_settings != null)
            {
                _settings.PinnedApps = _pinnedKeys.Count == 0
                    ? null
                    : _pinnedKeys.OrderBy(k => k, StringComparer.OrdinalIgnoreCase).ToList();
                _settings.Save();
            }
            UpdateWidgetApps();
        }

        /// <summary>
        /// The filter switches on persisted pins (not on running rows), so the widget
        /// stays pinned-only even while a pinned app happens to be closed.
        /// </summary>
        private void UpdateWidgetApps()
        {
            List<AppRowViewModel> desired = _pinnedKeys.Count > 0
                ? Apps.Where(a => a.IsPinned).ToList()
                : Apps.ToList();

            for (int i = WidgetApps.Count - 1; i >= 0; i--)
            {
                if (!desired.Contains(WidgetApps[i]))
                {
                    WidgetApps.RemoveAt(i);
                }
            }
            for (int i = 0; i < desired.Count; i++)
            {
                int existing = WidgetApps.IndexOf(desired[i]);
                if (existing < 0)
                {
                    WidgetApps.Insert(Math.Min(i, WidgetApps.Count), desired[i]);
                }
                else if (existing != i)
                {
                    WidgetApps.Move(existing, i);
                }
            }

            HasNoWidgetApps = WidgetApps.Count == 0;
        }

        internal bool IsSyncing => _syncing;

        internal static void Try(Action action)
        {
            try
            {
                action();
            }
            catch (Exception ex)
            {
                Debug.WriteLine("audio operation failed: " + ex.Message);
            }
        }
    }

    public class AppRowViewModel : ViewModelBase
    {
        private readonly MainViewModel _owner;
        private readonly AudioService _service;
        private AppAudio _app;

        public AppRowViewModel(MainViewModel owner, AudioService service, string key,
            bool pinned = false)
        {
            _owner = owner;
            _service = service;
            Key = key;
            _isPinned = pinned;
        }

        public string Key { get; }

        private bool _isPinned;
        public bool IsPinned
        {
            get => _isPinned;
            set
            {
                if (Set(ref _isPinned, value))
                {
                    _owner.OnPinChanged(Key, value);
                }
            }
        }

        private string _displayName;
        public string DisplayName
        {
            get => _displayName;
            set => Set(ref _displayName, value);
        }

        private string _detail;
        public string Detail
        {
            get => _detail;
            set => Set(ref _detail, value);
        }

        private ImageSource _icon;
        public ImageSource Icon
        {
            get => _icon;
            set => Set(ref _icon, value);
        }

        private double _volume;
        public double Volume
        {
            get => _volume;
            set
            {
                if (!Set(ref _volume, value) || _owner.IsSyncing)
                {
                    return;
                }
                var app = _app;
                if (app != null)
                {
                    MainViewModel.Try(() => _service.SetAppVolume(app, (float)(value / 100.0)));
                }
            }
        }

        private bool _isMuted;
        public bool IsMuted
        {
            get => _isMuted;
            set
            {
                if (!Set(ref _isMuted, value) || _owner.IsSyncing)
                {
                    return;
                }
                var app = _app;
                if (app != null)
                {
                    MainViewModel.Try(() => _service.SetAppMute(app, value));
                }
            }
        }

        private DeviceOption _selectedRoute;
        public DeviceOption SelectedRoute
        {
            get => _selectedRoute;
            set
            {
                if (!Set(ref _selectedRoute, value) || _owner.IsSyncing || value == null)
                {
                    return;
                }
                var app = _app;
                if (app != null)
                {
                    MainViewModel.Try(() => _service.SetAppDevice(app, value.Id));
                }
            }
        }

        public void ToggleMute()
        {
            IsMuted = !IsMuted;
        }

        /// <summary>Called during refresh (owner._syncing == true) to mirror actual audio state.</summary>
        public void SyncFrom(AppAudio app, IList<DeviceOption> routeOptions)
        {
            _app = app;

            DisplayName = app.DisplayName;
            Detail = app.IsSystemSounds
                ? "Windows"
                : app.ProcessName + (app.Pids.Count > 1 ? "  ×" + app.Pids.Count : "");
            if (_icon == null)
            {
                Icon = IconCache.GetIcon(app.ExePath);
            }

            _volume = Math.Round(app.Volume * 100);
            Raise(nameof(Volume));
            _isMuted = app.IsMuted;
            Raise(nameof(IsMuted));

            var route = routeOptions.FirstOrDefault(o =>
                string.Equals(o.Id, app.RoutedDeviceId, StringComparison.OrdinalIgnoreCase))
                ?? routeOptions.FirstOrDefault(); // fall back to "system default"
            if (!ReferenceEquals(_selectedRoute, route))
            {
                _selectedRoute = route;
                Raise(nameof(SelectedRoute));
            }
        }
    }

    internal static class IconCache
    {
        private static readonly Dictionary<string, ImageSource> Cache =
            new Dictionary<string, ImageSource>(StringComparer.OrdinalIgnoreCase);

        public static ImageSource GetIcon(string exePath)
        {
            if (string.IsNullOrEmpty(exePath))
            {
                return null;
            }
            if (Cache.TryGetValue(exePath, out ImageSource cached))
            {
                return cached;
            }

            ImageSource result = null;
            try
            {
                using (var icon = System.Drawing.Icon.ExtractAssociatedIcon(exePath))
                {
                    if (icon != null)
                    {
                        result = Imaging.CreateBitmapSourceFromHIcon(
                            icon.Handle, Int32Rect.Empty,
                            BitmapSizeOptions.FromWidthAndHeight(32, 32));
                        result.Freeze();
                    }
                }
            }
            catch
            {
                result = null;
            }

            Cache[exePath] = result;
            return result;
        }
    }
}

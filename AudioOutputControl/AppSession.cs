using System;
using System.Windows.Input;
using System.Windows.Threading;

namespace AudioOutputControl
{
    /// <summary>
    /// State shared between the main window and the desktop widget:
    /// a single MainViewModel and the 2-second refresh poll.
    /// </summary>
    public class AppSession
    {
        private readonly DispatcherTimer _refreshTimer;

        public MainViewModel ViewModel { get; }
        public Settings Settings { get; }

        public AppSession()
        {
            Settings = Settings.Load();
            ViewModel = new MainViewModel(Settings);

            _refreshTimer = new DispatcherTimer
            {
                Interval = TimeSpan.FromSeconds(2),
            };
            _refreshTimer.Tick += (s, e) =>
            {
                // Skip while a dropdown is open or the user is dragging a slider,
                // so the poll does not fight with active input.
                if (Mouse.Captured != null)
                {
                    return;
                }
                ViewModel.Refresh();
            };
        }

        public void Start()
        {
            ViewModel.Refresh();
            _refreshTimer.Start();
        }

        public void SaveSettings()
        {
            Settings.Save();
        }
    }
}

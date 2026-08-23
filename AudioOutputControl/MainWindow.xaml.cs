using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;

namespace AudioOutputControl
{
    public partial class MainWindow : Window
    {
        private readonly MainViewModel _viewModel = new MainViewModel();
        private readonly DispatcherTimer _refreshTimer;

        public MainWindow()
        {
            InitializeComponent();
            DataContext = _viewModel;

            SourceInitialized += (s, e) => EnableDarkTitleBar();
            Loaded += (s, e) => _viewModel.Refresh();

            _refreshTimer = new DispatcherTimer
            {
                Interval = TimeSpan.FromSeconds(2),
            };
            _refreshTimer.Tick += (s, e) =>
            {
                // Skip while a dropdown is open or the user is dragging a slider,
                // so the poll does not fight with active input.
                if (IsUserInteracting())
                {
                    return;
                }
                _viewModel.Refresh();
            };
            _refreshTimer.Start();
        }

        private bool IsUserInteracting()
        {
            return System.Windows.Input.Mouse.Captured != null;
        }

        private void OnRefreshClick(object sender, RoutedEventArgs e)
        {
            _viewModel.Refresh();
        }

        // ---- Dark title bar (Windows 10 1809+ / 11) ----

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private void EnableDarkTitleBar()
        {
            const int DwmwaUseImmersiveDarkMode = 20;
            var hwnd = new WindowInteropHelper(this).Handle;
            int enabled = 1;
            DwmSetWindowAttribute(hwnd, DwmwaUseImmersiveDarkMode, ref enabled, sizeof(int));
        }
    }
}

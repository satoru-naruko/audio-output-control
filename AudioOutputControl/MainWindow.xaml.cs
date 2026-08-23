using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace AudioOutputControl
{
    public partial class MainWindow : Window
    {
        public MainWindow()
        {
            InitializeComponent();

            var app = (App)Application.Current;
            DataContext = app.Session.ViewModel;

            SourceInitialized += (s, e) => EnableDarkTitleBar();

            // Closing the window keeps the app running in the tray.
            Closing += (s, e) =>
            {
                if (!app.IsExiting)
                {
                    e.Cancel = true;
                    Hide();
                }
            };
        }

        private void OnRefreshClick(object sender, RoutedEventArgs e)
        {
            ((MainViewModel)DataContext).Refresh();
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

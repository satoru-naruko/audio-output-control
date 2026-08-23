using System;
using System.Threading;
using System.Windows;
using WinForms = System.Windows.Forms;

namespace AudioOutputControl
{
    public partial class App : Application
    {
        private const string MutexName = "AudioOutputControl.SingleInstance";
        private const string ShowSignalName = "AudioOutputControl.ShowSignal";

        private Mutex _singleInstanceMutex;
        private EventWaitHandle _showSignal;
        private RegisteredWaitHandle _showSignalWait;
        private WinForms.NotifyIcon _trayIcon;
        private WinForms.ToolStripMenuItem _widgetMenuItem;
        private WinForms.ToolStripMenuItem _topmostMenuItem;
        private WinForms.ToolStripMenuItem _attachMenuItem;
        private MainWindow _mainWindow;
        private WidgetWindow _widgetWindow;

        public AppSession Session { get; private set; }

        /// <summary>True once the app is really quitting, so Closing handlers stop hiding windows.</summary>
        public bool IsExiting { get; private set; }

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);

            bool widgetMode = e.Args.Length == 1 &&
                string.Equals(e.Args[0], "--widget", StringComparison.OrdinalIgnoreCase);

            // CLI mode (Stream Deck etc.): run the command headless and exit.
            if (e.Args.Length > 0 && !widgetMode)
            {
                int exitCode = Cli.CommandLine.Run(e.Args);
                Shutdown(exitCode);
                return;
            }

            // GUI mode: single instance. A second launch signals the running
            // instance to show its main window instead of silently exiting.
            _singleInstanceMutex = new Mutex(true, MutexName, out bool createdNew);
            if (!createdNew)
            {
                try
                {
                    using (var signal = EventWaitHandle.OpenExisting(ShowSignalName))
                    {
                        signal.Set();
                    }
                }
                catch (WaitHandleCannotBeOpenedException)
                {
                }
                Shutdown(0);
                return;
            }

            _showSignal = new EventWaitHandle(false, EventResetMode.AutoReset, ShowSignalName);
            _showSignalWait = ThreadPool.RegisterWaitForSingleObject(
                _showSignal,
                (state, timedOut) => Dispatcher.BeginInvoke(new Action(ShowMainWindow)),
                null, -1, false);

            SessionEnding += (s, args) =>
            {
                IsExiting = true;
                _widgetWindow?.SavePosition();
                Session?.SaveSettings();
            };

            Session = new AppSession();
            Session.Start();

            CreateTrayIcon();

            if (widgetMode)
            {
                Session.Settings.WidgetVisible = true;
            }
            if (Session.Settings.WidgetVisible)
            {
                ShowWidget();
            }
            if (!widgetMode)
            {
                ShowMainWindow();
            }
        }

        protected override void OnExit(ExitEventArgs e)
        {
            _trayIcon?.Dispose();
            _showSignalWait?.Unregister(null);
            _showSignal?.Dispose();
            _singleInstanceMutex?.Dispose();
            base.OnExit(e);
        }

        // ---- Windows ----

        public void ShowMainWindow()
        {
            if (_mainWindow == null)
            {
                _mainWindow = new MainWindow();
                MainWindow = _mainWindow;
            }
            _mainWindow.Show();
            if (_mainWindow.WindowState == WindowState.Minimized)
            {
                _mainWindow.WindowState = WindowState.Normal;
            }
            _mainWindow.Activate();
        }

        public void ShowWidget()
        {
            if (_widgetWindow == null)
            {
                _widgetWindow = new WidgetWindow(Session);
                // An Explorer restart destroys the WorkerW parent (and with it the
                // widget) when attached to the desktop; allow re-creation from the tray.
                _widgetWindow.Closed += (s, e) => _widgetWindow = null;
            }
            _widgetWindow.Show();
            Session.Settings.WidgetVisible = true;
            Session.SaveSettings();
        }

        public void HideWidget()
        {
            _widgetWindow?.Hide();
            Session.Settings.WidgetVisible = false;
            Session.SaveSettings();
        }

        /// <summary>Hide all windows without touching the persisted widget setting.</summary>
        private void MinimizeToTray()
        {
            _mainWindow?.Hide();
            _widgetWindow?.Hide();
        }

        private void ExitApplication()
        {
            IsExiting = true;
            _widgetWindow?.SavePosition();
            Session?.SaveSettings();
            Shutdown(0);
        }

        // ---- Tray icon ----

        private void CreateTrayIcon()
        {
            var menu = new WinForms.ContextMenuStrip();

            var openItem = new WinForms.ToolStripMenuItem("メインウィンドウを開く");
            openItem.Click += (s, e) => ShowMainWindow();

            _widgetMenuItem = new WinForms.ToolStripMenuItem("ウィジェットを表示");
            _widgetMenuItem.Click += (s, e) =>
            {
                if (_widgetWindow != null && _widgetWindow.IsVisible)
                {
                    HideWidget();
                }
                else
                {
                    ShowWidget();
                }
            };

            _topmostMenuItem = new WinForms.ToolStripMenuItem("ウィジェットを最前面に表示")
            {
                ToolTipText = "ブラウザなど他のウィンドウの上に常に表示します(OFFで壁紙直上の最背面)",
            };
            _topmostMenuItem.Click += (s, e) =>
            {
                bool enable = !Session.Settings.WidgetTopmost;
                Session.Settings.WidgetTopmost = enable;
                if (enable)
                {
                    // Topmost and the desktop layer are mutually exclusive.
                    Session.Settings.AttachToDesktop = false;
                }
                Session.SaveSettings();
                _widgetWindow?.ApplyTopmost(enable);
            };

            _attachMenuItem = new WinForms.ToolStripMenuItem("ウィジェットをデスクトップに固定(Win+D対応)")
            {
                ToolTipText = "壁紙レイヤーに貼り付けて「デスクトップの表示」でも隠れないようにします(最前面表示はOFFになります)",
            };
            _attachMenuItem.Click += (s, e) =>
            {
                bool enable = !Session.Settings.AttachToDesktop;
                Session.Settings.AttachToDesktop = enable;
                if (enable && Session.Settings.WidgetTopmost)
                {
                    Session.Settings.WidgetTopmost = false;
                    // Dropping out of topmost re-parents into the desktop layer too.
                    _widgetWindow?.ApplyTopmost(false);
                }
                else
                {
                    _widgetWindow?.ApplyDesktopAttach(enable);
                }
                Session.SaveSettings();
            };

            var minimizeItem = new WinForms.ToolStripMenuItem("最小化(トレイへ格納)");
            minimizeItem.Click += (s, e) => MinimizeToTray();

            var exitItem = new WinForms.ToolStripMenuItem("終了");
            exitItem.Click += (s, e) => ExitApplication();

            menu.Items.Add(openItem);
            menu.Items.Add(_widgetMenuItem);
            menu.Items.Add(_topmostMenuItem);
            menu.Items.Add(_attachMenuItem);
            menu.Items.Add(new WinForms.ToolStripSeparator());
            menu.Items.Add(minimizeItem);
            menu.Items.Add(exitItem);
            menu.Opening += (s, e) =>
            {
                _widgetMenuItem.Checked = _widgetWindow != null && _widgetWindow.IsVisible;
                _topmostMenuItem.Checked = Session.Settings.WidgetTopmost;
                _attachMenuItem.Checked = Session.Settings.AttachToDesktop;
            };

            _trayIcon = new WinForms.NotifyIcon
            {
                Text = "Audio Output Control",
                Icon = LoadTrayIcon(),
                ContextMenuStrip = menu,
                Visible = true,
            };
            _trayIcon.DoubleClick += (s, e) => ShowMainWindow();
        }

        private static System.Drawing.Icon LoadTrayIcon()
        {
            try
            {
                string exePath = System.Diagnostics.Process.GetCurrentProcess().MainModule?.FileName;
                if (!string.IsNullOrEmpty(exePath))
                {
                    var icon = System.Drawing.Icon.ExtractAssociatedIcon(exePath);
                    if (icon != null)
                    {
                        return icon;
                    }
                }
            }
            catch
            {
            }
            return System.Drawing.SystemIcons.Application;
        }
    }
}

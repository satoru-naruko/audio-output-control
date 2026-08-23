using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;

namespace AudioOutputControl
{
    /// <summary>
    /// Borderless desktop widget. Either kept above all other windows (topmost,
    /// the default) or glued to the bottom of the z-order just above the
    /// wallpaper (Rainmeter-style), per <see cref="Settings.WidgetTopmost"/>.
    /// </summary>
    public partial class WidgetWindow : Window
    {
        private readonly AppSession _session;
        private bool _attachedToDesktop;
        private bool _topmost;

        public WidgetWindow(AppSession session)
        {
            _session = session;
            InitializeComponent();
            DataContext = session.ViewModel;
            RestorePosition();

            // Closing the widget just hides it; the app keeps running in the tray.
            Closing += (s, e) =>
            {
                if (!((App)Application.Current).IsExiting)
                {
                    e.Cancel = true;
                    Hide();
                }
            };
        }

        protected override void OnSourceInitialized(EventArgs e)
        {
            base.OnSourceInitialized(e);
            var hwnd = new WindowInteropHelper(this).Handle;

            // Tool window: hidden from Alt+Tab.
            int exStyle = GetWindowLong(hwnd, GwlExstyle);
            SetWindowLong(hwnd, GwlExstyle, exStyle | WsExToolwindow);

            HwndSource.FromHwnd(hwnd)?.AddHook(KeepAtBottomHook);

            _topmost = _session.Settings.WidgetTopmost;
            if (_topmost)
            {
                Topmost = true;
            }
            else
            {
                SetWindowPos(hwnd, HwndBottom, 0, 0, 0, 0, SwpNosize | SwpNomove | SwpNoactivate);
                if (_session.Settings.AttachToDesktop)
                {
                    _attachedToDesktop = DesktopAttachment.Attach(hwnd);
                }
            }
        }

        /// <summary>Switch between always-on-top and bottom-of-z-order modes.</summary>
        public void ApplyTopmost(bool topmost)
        {
            _topmost = topmost;
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd == IntPtr.Zero)
            {
                return; // Not shown yet; OnSourceInitialized will apply the setting.
            }
            if (topmost)
            {
                if (_attachedToDesktop)
                {
                    DesktopAttachment.Detach(hwnd);
                    _attachedToDesktop = false;
                }
                Topmost = true;
            }
            else
            {
                Topmost = false;
                if (_session.Settings.AttachToDesktop)
                {
                    _attachedToDesktop = DesktopAttachment.Attach(hwnd);
                }
                else
                {
                    SetWindowPos(hwnd, HwndBottom, 0, 0, 0, 0, SwpNosize | SwpNomove | SwpNoactivate);
                }
            }
        }

        /// <summary>Attach to / detach from the desktop layer (Win+D resistance).</summary>
        public void ApplyDesktopAttach(bool attach)
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd == IntPtr.Zero || attach == _attachedToDesktop)
            {
                return;
            }
            if (attach)
            {
                _attachedToDesktop = DesktopAttachment.Attach(hwnd);
            }
            else
            {
                DesktopAttachment.Detach(hwnd);
                _attachedToDesktop = false;
            }
        }

        private void OnHeaderMouseDown(object sender, MouseButtonEventArgs e)
        {
            if (e.ChangedButton != MouseButton.Left)
            {
                return;
            }
            try
            {
                DragMove();
            }
            catch (InvalidOperationException)
            {
                // Button was released before DragMove could start.
            }
            SavePosition();
        }

        private void OnOpenMainClick(object sender, RoutedEventArgs e)
        {
            ((App)Application.Current).ShowMainWindow();
        }

        private void OnHideClick(object sender, RoutedEventArgs e)
        {
            ((App)Application.Current).HideWidget();
        }

        private void RestorePosition()
        {
            double? left = _session.Settings.WidgetLeft;
            double? top = _session.Settings.WidgetTop;
            if (left.HasValue && top.HasValue && IsOnScreen(left.Value, top.Value))
            {
                Left = left.Value;
                Top = top.Value;
            }
            else
            {
                Rect work = SystemParameters.WorkArea;
                Left = work.Right - Width - 16;
                Top = work.Top + 16;
            }
        }

        /// <summary>Reject saved positions that fell off the (possibly changed) monitor layout.</summary>
        private static bool IsOnScreen(double left, double top)
        {
            double screenLeft = SystemParameters.VirtualScreenLeft;
            double screenTop = SystemParameters.VirtualScreenTop;
            return left >= screenLeft - 32 &&
                   top >= screenTop - 32 &&
                   left <= screenLeft + SystemParameters.VirtualScreenWidth - 48 &&
                   top <= screenTop + SystemParameters.VirtualScreenHeight - 48;
        }

        public void SavePosition()
        {
            double left = Left;
            double top = Top;

            // While parented to WorkerW, Left/Top are parent-relative; persist the
            // actual screen position so it round-trips through RestorePosition.
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd != IntPtr.Zero &&
                DesktopAttachment.TryGetScreenPosition(hwnd, out int px, out int py))
            {
                var transform = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice;
                if (transform.HasValue)
                {
                    var dip = transform.Value.Transform(new System.Windows.Point(px, py));
                    left = dip.X;
                    top = dip.Y;
                }
            }

            _session.Settings.WidgetLeft = left;
            _session.Settings.WidgetTop = top;
            _session.SaveSettings();
        }

        // ---- Keep the window glued to the bottom of the z-order ----

        private const int WmWindowPosChanging = 0x0046;
        private static readonly IntPtr HwndBottom = new IntPtr(1);

        [StructLayout(LayoutKind.Sequential)]
        private struct WindowPos
        {
            public IntPtr hwnd;
            public IntPtr hwndInsertAfter;
            public int x;
            public int y;
            public int cx;
            public int cy;
            public uint flags;
        }

        private IntPtr KeepAtBottomHook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            // Only force bottom in plain widget mode: inside the WorkerW layer
            // z-order no longer needs forcing, and topmost mode wants the opposite.
            if (msg == WmWindowPosChanging && !_attachedToDesktop && !_topmost)
            {
                var pos = (WindowPos)Marshal.PtrToStructure(lParam, typeof(WindowPos));
                pos.hwndInsertAfter = HwndBottom;
                pos.flags &= ~SwpNozorder;
                Marshal.StructureToPtr(pos, lParam, false);
            }
            return IntPtr.Zero;
        }

        private const int GwlExstyle = -20;
        private const int WsExToolwindow = 0x0080;
        private const uint SwpNosize = 0x0001;
        private const uint SwpNomove = 0x0002;
        private const uint SwpNozorder = 0x0004;
        private const uint SwpNoactivate = 0x0010;

        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr hwnd, int index);

        [DllImport("user32.dll")]
        private static extern int SetWindowLong(IntPtr hwnd, int index, int value);

        [DllImport("user32.dll")]
        private static extern bool SetWindowPos(IntPtr hwnd, IntPtr insertAfter,
            int x, int y, int cx, int cy, uint flags);
    }
}

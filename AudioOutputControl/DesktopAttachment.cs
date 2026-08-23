using System;
using System.Runtime.InteropServices;

namespace AudioOutputControl
{
    /// <summary>
    /// Re-parents a window into the desktop's WorkerW layer (the Rainmeter
    /// technique) so "Show desktop" (Win+D) no longer hides it. The 0x052C
    /// message and the WorkerW layout are undocumented, so every step degrades
    /// gracefully: on failure the window simply stays a normal bottom-most one.
    /// </summary>
    internal static class DesktopAttachment
    {
        /// <summary>Move the window into the desktop layer, keeping its screen position.</summary>
        public static bool Attach(IntPtr hwnd)
        {
            IntPtr workerW = FindDesktopWorkerW();
            if (workerW == IntPtr.Zero || !GetWindowRect(hwnd, out Rect rect))
            {
                return false;
            }
            if (SetParent(hwnd, workerW) == IntPtr.Zero)
            {
                return false;
            }

            // SetParent re-interprets coordinates relative to the new parent's
            // client area; map the old screen position so the window stays put.
            var pt = new Point { X = rect.Left, Y = rect.Top };
            ScreenToClient(workerW, ref pt);
            SetWindowPos(hwnd, IntPtr.Zero, pt.X, pt.Y, 0, 0,
                SwpNosize | SwpNozorder | SwpNoactivate);
            return true;
        }

        /// <summary>Restore the window to a normal top-level, bottom-most window.</summary>
        public static void Detach(IntPtr hwnd)
        {
            GetWindowRect(hwnd, out Rect rect); // screen coords even for child windows
            SetParent(hwnd, IntPtr.Zero);
            SetWindowPos(hwnd, HwndBottom, rect.Left, rect.Top, 0, 0,
                SwpNosize | SwpNoactivate);
        }

        /// <summary>Screen position in device pixels, valid whether or not re-parented.</summary>
        public static bool TryGetScreenPosition(IntPtr hwnd, out int left, out int top)
        {
            if (GetWindowRect(hwnd, out Rect rect))
            {
                left = rect.Left;
                top = rect.Top;
                return true;
            }
            left = top = 0;
            return false;
        }

        private static IntPtr FindDesktopWorkerW()
        {
            IntPtr progman = FindWindow("Progman", null);
            if (progman == IntPtr.Zero)
            {
                return IntPtr.Zero;
            }

            // Ask Progman to spawn the wallpaper WorkerW. (0xD, 1) is the
            // Windows 11 24H2 variant, (0, 0) the classic one; extras are ignored.
            SendMessageTimeout(progman, 0x052C, new IntPtr(0xD), new IntPtr(0x1), 0, 1000, out _);
            SendMessageTimeout(progman, 0x052C, IntPtr.Zero, IntPtr.Zero, 0, 1000, out _);

            // Classic layout: the WorkerW to use is the top-level window right
            // after the one hosting SHELLDLL_DefView (the desktop-icon layer).
            IntPtr workerW = IntPtr.Zero;
            EnumWindows((top, l) =>
            {
                if (FindWindowEx(top, IntPtr.Zero, "SHELLDLL_DefView", null) != IntPtr.Zero)
                {
                    workerW = FindWindowEx(IntPtr.Zero, top, "WorkerW", null);
                    return false;
                }
                return true;
            }, IntPtr.Zero);
            if (workerW != IntPtr.Zero)
            {
                return workerW;
            }

            // Windows 11 24H2 layout: everything lives under Progman itself.
            workerW = FindWindowEx(progman, IntPtr.Zero, "WorkerW", null);
            return workerW != IntPtr.Zero ? workerW : progman;
        }

        private static readonly IntPtr HwndBottom = new IntPtr(1);
        private const uint SwpNosize = 0x0001;
        private const uint SwpNozorder = 0x0004;
        private const uint SwpNoactivate = 0x0010;

        [StructLayout(LayoutKind.Sequential)]
        private struct Rect
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct Point
        {
            public int X;
            public int Y;
        }

        private delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern IntPtr FindWindow(string className, string windowName);

        [DllImport("user32.dll")]
        private static extern IntPtr FindWindowEx(IntPtr parent, IntPtr childAfter,
            string className, string windowName);

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg,
            IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);

        [DllImport("user32.dll")]
        private static extern IntPtr SetParent(IntPtr hwnd, IntPtr newParent);

        [DllImport("user32.dll")]
        private static extern bool GetWindowRect(IntPtr hwnd, out Rect rect);

        [DllImport("user32.dll")]
        private static extern bool ScreenToClient(IntPtr hwnd, ref Point point);

        [DllImport("user32.dll")]
        private static extern bool SetWindowPos(IntPtr hwnd, IntPtr insertAfter,
            int x, int y, int cx, int cy, uint flags);
    }
}

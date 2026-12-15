using System.Runtime.InteropServices;
using System.Text;

namespace DesktopSharks;

internal static class Native
{
    internal const uint NoActivate = 0x0010;
    internal const uint NoZOrder = 0x0004;
    internal const uint NoMove = 0x0002;
    internal const uint NoSize = 0x0001;

    [StructLayout(LayoutKind.Sequential)]
    internal struct Point(int x, int y)
    {
        public int X = x, Y = y;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Size(int width, int height)
    {
        public int Width = width, Height = height;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Rect
    {
        public int Left, Top, Right, Bottom;
        public readonly Rectangle Bounds => Rectangle.FromLTRB(Left, Top, Right, Bottom);
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    internal readonly struct Blend
    {
        public readonly byte Operation, Flags, Opacity, AlphaFormat;
        public Blend() => (Operation, Flags, Opacity, AlphaFormat) = (0, 0, 255, 1);
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct BitmapInfo
    {
        public uint Size;
        public int Width, Height;
        public ushort Planes, BitsPerPixel;
        public uint Compression, ImageSize;
        public int XPixelsPerMeter, YPixelsPerMeter;
        public uint ColorsUsed, ColorsImportant, FirstColor;
    }

    [StructLayout(LayoutKind.Explicit, Size = 220)]
    internal struct DisplayMode
    {
        [FieldOffset(68)] public ushort Size;
        [FieldOffset(184)] public uint Frequency;
    }

    [DllImport("user32.dll", EntryPoint = "FindWindowW", CharSet = CharSet.Unicode)]
    internal static extern nint FindWindow(string className, string? windowName);
    [DllImport("user32.dll", EntryPoint = "FindWindowExW", CharSet = CharSet.Unicode)]
    internal static extern nint FindWindowEx(nint parent, nint after, string className, string? windowName);
    [DllImport("user32.dll")]
    internal static extern bool IsWindow(nint window);
    [DllImport("user32.dll")]
    internal static extern bool IsWindowVisible(nint window);
    [DllImport("user32.dll")]
    internal static extern nint GetParent(nint window);
    [DllImport("user32.dll")]
    internal static extern nint GetAncestor(nint window, uint flags);
    [DllImport("user32.dll")]
    internal static extern uint GetWindowThreadProcessId(nint window, out uint processId);
    [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW")]
    internal static extern nint SendMessageTimeout(nint window, uint message, nuint wParam, nint lParam,
                                                  uint flags, uint timeout, out nuint result);
    [DllImport("user32.dll")]
    internal static extern nint GetWindow(nint window, uint command);
    [DllImport("user32.dll", EntryPoint = "GetClassNameW", CharSet = CharSet.Unicode)]
    internal static extern int GetClassName(nint window, StringBuilder buffer, int capacity);
    [DllImport("user32.dll")]
    internal static extern bool GetCursorPos(out Point position);
    [DllImport("user32.dll")]
    internal static extern nint WindowFromPoint(Point point);
    [DllImport("user32.dll")]
    internal static extern nint GetForegroundWindow();
    [DllImport("user32.dll")]
    internal static extern bool IsZoomed(nint window);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")]
    private static extern nint GetWindowLongPtr(nint window, int index);
    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(nint window, out Rect rect);
    [DllImport("dwmapi.dll")]
    private static extern int DwmGetWindowAttribute(nint window, uint attribute, out Rect rect, int size);
    [DllImport("user32.dll")]
    internal static extern bool ScreenToClient(nint window, ref Point point);
    [DllImport("user32.dll")]
    internal static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")]
    internal static extern nint MonitorFromPoint(Point point, uint flags);
    [DllImport("shcore.dll")]
    internal static extern int GetDpiForMonitor(nint monitor, int type, out uint dpiX, out uint dpiY);
    [DllImport("user32.dll", EntryPoint = "EnumDisplaySettingsW", CharSet = CharSet.Unicode)]
    internal static extern bool EnumDisplaySettings(string device, int mode, ref DisplayMode settings);
    [DllImport("user32.dll", EntryPoint = "CreateWindowExW", CharSet = CharSet.Unicode, SetLastError = true)]
    internal static extern nint CreateWindowEx(uint extendedStyle, string className, string title,
                                               uint style, int x, int y, int width, int height,
                                               nint parent, nint menu, nint module, nint createParam);
    [DllImport("user32.dll")]
    internal static extern bool DestroyWindow(nint window);
    [DllImport("user32.dll")]
    internal static extern bool ShowWindow(nint window, int status);
    [DllImport("user32.dll", SetLastError = true)]
    internal static extern bool UpdateLayeredWindow(nint window, nint targetDc, nint target, in Size size,
                                                    nint sourceDc, in Point source, uint color, in Blend blend,
                                                    uint flags);
    [DllImport("gdi32.dll", SetLastError = true)]
    internal static extern nint CreateCompatibleDC(nint dc);
    [DllImport("gdi32.dll", SetLastError = true)]
    internal static extern nint CreateDIBSection(nint dc, in BitmapInfo information, uint usage,
                                                 out nint pixels, nint section, uint offset);
    [DllImport("gdi32.dll")]
    internal static extern nint SelectObject(nint dc, nint handle);
    [DllImport("gdi32.dll")]
    internal static extern bool DeleteObject(nint handle);
    [DllImport("gdi32.dll")]
    internal static extern bool DeleteDC(nint dc);

    internal static bool TryGetOpaqueWindowBounds(nint window, out Rect rect)
    {
        rect = default;
        const int extendedStyle = -20;
        const int layeredOrTransparent = 0x00080020;
        const uint visibleFrame = 9;
        if (window == 0 || !IsWindowVisible(window)
            || (GetWindowLongPtr(window, extendedStyle) & layeredOrTransparent) != 0)
            return false;

        return DwmGetWindowAttribute(window, visibleFrame, out rect, Marshal.SizeOf<Rect>()) == 0
            || GetWindowRect(window, out rect);
    }
}

internal readonly record struct DesktopDisplay(string Name, Rectangle Bounds, float Scale, int RefreshRate, bool Primary)
{
    public static DesktopDisplay[] GetAll() => Screen.AllScreens.Select(screen =>
    {
        var bounds = screen.Bounds;
        var mode = new Native.DisplayMode { Size = 220 };
        var rate = Native.EnumDisplaySettings(screen.DeviceName, -1, ref mode) && mode.Frequency > 1
            ? (int)mode.Frequency : 60;
        var monitor = Native.MonitorFromPoint(new Native.Point(bounds.Left + bounds.Width / 2,
                                                               bounds.Top + bounds.Height / 2), 2);
        var scale = Native.GetDpiForMonitor(monitor, 0, out var dpi, out _) >= 0 && dpi > 0 ? dpi / 96f : 1;
        return new DesktopDisplay(screen.DeviceName, bounds, scale, rate, screen.Primary);
    }).ToArray();
}

internal sealed record DesktopLayer(nint Parent, nint IconHost, nint InsertAfter, uint Explorer)
{
    private const string DesktopView = "SHELLDLL_DefView";
    private const string Worker = "WorkerW";

    public bool IsAlive
    {
        get
        {
            Native.GetWindowThreadProcessId(Parent, out var owner);
            return owner == Explorer && Native.IsWindow(IconHost)
                && (InsertAfter == 0 || Native.GetParent(InsertAfter) == Parent);
        }
    }

    public bool Contains(nint window)
    {
        if (window == 0) return false;
        var root = Native.GetAncestor(window, 2);
        return root == Parent || root == IconHost;
    }

    public static DesktopLayer? Find()
    {
        var program = Native.FindWindow("Progman", null);
        if (program == 0) return null;
        Native.GetWindowThreadProcessId(program, out var explorer);
        var existing = Locate(program, explorer);
        if (existing != null) return existing;

        // Explorer has no public wallpaper-host API. Request its worker via a bounded shell message.
        const uint createWorker = 0x052C;
        const uint abortIfHung = 0x2;
        Native.SendMessageTimeout(program, createWorker, 0xD, 0, abortIfHung, 180, out _);
        Native.SendMessageTimeout(program, createWorker, 0xD, 1, abortIfHung, 180, out _);
        existing = Locate(program, explorer);
        if (existing != null) return existing;
        Native.SendMessageTimeout(program, createWorker, 0, 0, abortIfHung, 180, out _);
        return Locate(program, explorer);
    }

    private static DesktopLayer? Locate(nint program, uint explorer)
    {
        var icons = Native.FindWindowEx(program, 0, DesktopView, null);
        if (icons != 0 && Native.FindWindowEx(program, 0, Worker, null) != 0)
            return new DesktopLayer(program, program, icons, explorer);

        // Older Explorer layouts keep the wallpaper in a top-level worker behind the icon host.
        var iconHost = icons != 0 ? program : 0;
        for (nint window = 0; iconHost == 0;)
        {
            window = Native.FindWindowEx(0, window, Worker, null);
            if (window == 0) return null;
            if (Native.FindWindowEx(window, 0, DesktopView, null) != 0)
                iconHost = window;
        }
        var name = new StringBuilder(64);
        for (var window = Native.GetWindow(iconHost, 2); window != 0; window = Native.GetWindow(window, 2))
        {
            Native.GetWindowThreadProcessId(window, out var owner);
            if (owner == explorer && Native.IsWindowVisible(window)
                && Native.GetClassName(window, name, name.Capacity) > 0 && name.ToString() == Worker
                && Native.FindWindowEx(window, 0, DesktopView, null) == 0)
                return new DesktopLayer(window, iconHost, 0, explorer);
        }
        return null;
    }
}

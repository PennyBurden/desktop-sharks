using System.Diagnostics;

namespace DesktopSharks;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using var instance = new Mutex(true, @"Local\DesktopSharks", out var first);
        if (!first)
        {
            MessageBox.Show("桌面鲨鱼已在任务栏通知区域运行。", "桌面鲨鱼",
                            MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        using var aquarium = new Aquarium();
        Application.Run(aquarium);
    }
}

internal sealed class Aquarium : ApplicationContext
{
    private readonly SettingsStore store = SettingsStore.ForCurrentUser();
    private readonly SchoolConfiguration configuration;
    private readonly SharkRenderer renderer = new(new MaskAtlas());
    private readonly Control dispatcher = new();
    private readonly FrameClock frameClock;
    private readonly NotifyIcon tray;
    private readonly Icon? icon;
    private readonly ContextMenuStrip trayMenu = new();
    private readonly ToolStripMenuItem pause;
    private readonly System.Windows.Forms.Timer update = new() { Interval = 1200 };
    private readonly System.Windows.Forms.Timer save = new() { Interval = 260 };
    private readonly Stopwatch uptime = Stopwatch.StartNew();
    private readonly List<DesktopSurface> surfaces = [];
    private DesktopLayer? layer;
    private SettingsForm? settings;
    private bool refreshing, paused, exiting, disposed, dirty, settingsSaved = true;

    public Aquarium()
    {
        configuration = store.Load();
        _ = dispatcher.Handle;
        frameClock = new FrameClock(dispatcher, PaintFrame);
        icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        trayMenu.Items.Add("设置", null, (_, _) => OpenSettings());
        pause = new ToolStripMenuItem("暂停游动", null, (_, _) => TogglePause());
        trayMenu.Items.Add(pause);
        trayMenu.Items.Add(new ToolStripSeparator());
        trayMenu.Items.Add("退出桌面鲨鱼", null, (_, _) => ExitThread());
        tray = new NotifyIcon { Icon = icon ?? SystemIcons.Application, Text = "桌面鲨鱼",
                                ContextMenuStrip = trayMenu, Visible = true };
        tray.MouseClick += (_, args) => { if (args.Button == MouseButtons.Left) OpenSettings(); };
        update.Tick += async (_, _) => await RefreshDesktop();
        save.Tick += (_, _) => SaveSettings();
        update.Start();
        dispatcher.BeginInvoke((Action)(async () => await RefreshDesktop()));
    }

    private void OpenSettings()
    {
        if (settings == null)
        {
            settings = new SettingsForm(configuration, icon ?? SystemIcons.Application);
            settings.Changed += ConfigurationChanged;
            settings.PauseRequested += TogglePause;
            settings.QuitRequested += ExitThread;
        }
        settings.Open();
        ReportStatus();
    }

    private void ConfigurationChanged()
    {
        foreach (var surface in surfaces) surface.Apply(configuration);
        dirty = true;
        save.Stop();
        save.Start();
        AdjustClock();
        DrawStill();
        ReportStatus();
    }

    private void SaveSettings()
    {
        save.Stop();
        if (!dirty) return;
        settingsSaved = store.Save(configuration);
        dirty = !settingsSaved;
        if (!exiting) ReportStatus();
    }

    private void TogglePause()
    {
        paused = !paused;
        pause.Text = paused ? "继续游动" : "暂停游动";
        AdjustClock();
        if (paused) DrawStill();
        ReportStatus();
    }

    private async Task RefreshDesktop()
    {
        if (exiting) return;
        var displays = DesktopDisplay.GetAll();
        var activeLayer = layer?.IsAlive == true ? layer : DesktopLayer.Find();
        if (layer != activeLayer)
        {
            foreach (var surface in surfaces) surface.Dispose();
            surfaces.Clear();
            layer = activeLayer;
        }
        if (activeLayer != null)
        {
            foreach (var surface in surfaces.Where(surface => !displays.Contains(surface.Display)).ToArray())
            {
                surface.Dispose();
                surfaces.Remove(surface);
            }
            foreach (var display in displays.Where(display => surfaces.All(surface => surface.Display != display)))
            {
                var surface = new DesktopSurface(display, activeLayer);
                surface.Apply(configuration, initial: true);
                surfaces.Add(surface);
            }
        }

        ReportVisibility();
        AdjustClock();
        ReportStatus();
        if (refreshing || surfaces.Count == 0 || configuration.Total == 0) return;

        var current = surfaces.ToDictionary(surface => surface.Display, surface => surface.LastWallpaper);
        refreshing = true;
        try
        {
            var updated = await Task.Run(() => Wallpaper.Read(current.Keys.ToArray())
                .Where(wallpaper => current[wallpaper.Display] != wallpaper)
                .Select(wallpaper => (Wallpaper: wallpaper, Characters: CharacterField.Build(wallpaper))).ToArray());
            if (exiting) return;
            foreach (var (wallpaper, characters) in updated)
                surfaces.FirstOrDefault(surface => surface.Display == wallpaper.Display)?.SetWallpaper(wallpaper, characters);
            if (paused && updated.Length > 0) DrawStill();
        }
        catch (Exception error) when (error is IOException or ArgumentException or UnauthorizedAccessException
                                      or System.Runtime.InteropServices.ExternalException)
        {
            Debug.WriteLine(error.Message);
        }
        finally
        {
            refreshing = false;
            if (!exiting) ReportStatus();
        }
    }

    private void ReportVisibility()
    {
        var foreground = Native.GetForegroundWindow();
        Native.Rect frame = default;
        var coveringWindow = layer != null && !layer.Contains(foreground)
                             && Native.GetWindowRect(foreground, out frame);
        foreach (var surface in surfaces)
        {
            var intersection = Rectangle.Intersect(surface.Display.Bounds, frame.Bounds);
            surface.Covered = coveringWindow && intersection.Width >= surface.Display.Bounds.Width - 2
                              && intersection.Height >= surface.Display.Bounds.Height - 2;
        }
    }

    private void AdjustClock()
    {
        var rate = paused || configuration.Total == 0 ? 0
            : surfaces.Where(surface => !surface.Covered).Select(surface => surface.Display.RefreshRate)
                      .DefaultIfEmpty(0).Max();
        frameClock.SetRate(Math.Clamp(rate, 0, 240));
    }

    private void PaintFrame()
    {
        if (exiting || paused || configuration.Total == 0 || layer == null) return;
        var now = uptime.Elapsed.TotalSeconds;
        Point? cursor = configuration.CursorAvoidance && Native.GetCursorPos(out var point)
                     && layer.Contains(Native.WindowFromPoint(point)) ? new Point(point.X, point.Y) : null;
        foreach (var surface in surfaces)
            if (!surface.Covered) surface.Render(renderer, now, cursor, animated: true);
    }

    private void DrawStill()
    {
        var now = uptime.Elapsed.TotalSeconds;
        foreach (var surface in surfaces)
            surface.Render(renderer, now, null, animated: false);
    }

    private void ReportStatus()
    {
        if (settings?.Visible != true) return;
        var main = surfaces.FirstOrDefault(surface => surface.Display.Primary) ?? surfaces.FirstOrDefault();
        var fps = main?.FramesPerSecond(uptime.Elapsed.TotalSeconds);
        var animation = paused ? "已暂停" : main == null || !main.Presenting ? "正在连接 Windows 桌面"
                      : configuration.Total == 0 ? "添加鲨鱼后开始游动"
                      : main.Covered ? "桌面被窗口遮挡"
                      : fps is { } rate ? $"动画 {rate} FPS" : "等待桌面显示";
        var wallpaper = configuration.Total == 0 ? "添加鲨鱼后取色" : main?.WallpaperStatus ?? "等待桌面连接";
        settings.Report(animation, main?.Display.RefreshRate, wallpaper, paused, settingsSaved);
    }

    protected override void ExitThreadCore()
    {
        exiting = true;
        SaveSettings();
        tray.Visible = false;
        frameClock.SetRate(0);
        base.ExitThreadCore();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && !disposed)
        {
            disposed = true;
            exiting = true;
            update.Stop();
            save.Stop();
            frameClock.Dispose();
            foreach (var surface in surfaces) surface.Dispose();
            renderer.Dispose();
            settings?.Dispose();
            tray.Dispose();
            trayMenu.Dispose();
            icon?.Dispose();
            update.Dispose();
            save.Dispose();
            dispatcher.Dispose();
        }
        base.Dispose(disposing);
    }
}

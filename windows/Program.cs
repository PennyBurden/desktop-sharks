using System.Diagnostics;
using Microsoft.Win32;

namespace DesktopSharks;

internal static class Program
{
    private const string SettingsRequest = @"Local\DesktopSharks.OpenSettings";

    [STAThread]
    private static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using var instance = new Mutex(true, @"Local\DesktopSharks", out var first);
        if (!first)
        {
            if (EventWaitHandle.TryOpenExisting(SettingsRequest, out var request))
            {
                using (request) request.Set();
            }
            else
            {
                MessageBox.Show("桌面鲨鱼已在任务栏通知区域运行。", "桌面鲨鱼",
                                MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            return;
        }
        using var settingsRequest = new EventWaitHandle(false, EventResetMode.AutoReset, SettingsRequest);
        using var aquarium = new Aquarium(settingsRequest);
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
    private readonly RegisteredWaitHandle settingsListener;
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
    private bool sessionActive = true;

    public Aquarium(EventWaitHandle settingsRequest)
    {
        var firstLaunch = !store.HasSavedSettings;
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
        settingsListener = ThreadPool.RegisterWaitForSingleObject(settingsRequest, (_, _) => Post(OpenSettings),
                                                                null, Timeout.Infinite, executeOnlyOnce: false);
        SystemEvents.SessionSwitch += SessionChanged;
        update.Start();
        Post(async () =>
        {
            if (firstLaunch)
            {
                OpenSettings();
                dirty = true;
                SaveSettings();
            }
            await RefreshDesktop();
        });
    }

    private void Post(Action action)
    {
        try
        {
            dispatcher.BeginInvoke((Action)(() => { if (!exiting) action(); }));
        }
        catch (InvalidOperationException) { }
    }

    private void SessionChanged(object sender, SessionSwitchEventArgs args)
    {
        if (args.Reason is not (SessionSwitchReason.SessionLock or SessionSwitchReason.SessionUnlock)) return;
        var active = args.Reason == SessionSwitchReason.SessionUnlock;
        Post(() =>
        {
            if (sessionActive == active) return;
            sessionActive = active;
            foreach (var surface in surfaces) surface.ResetAnimationTiming();
            AdjustClock();
            ReportStatus();
        });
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
        if (paused) DrawStill();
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
        if (exiting || !sessionActive) return;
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
        if (refreshing || configuration.Total == 0 || surfaces.All(surface => surface.Covered)) return;

        var observedAt = uptime.Elapsed.TotalSeconds;
        var current = surfaces.ToDictionary(surface => surface.Display,
                                            surface => (surface.LastWallpaper, surface.NextWallpaperRetry));
        refreshing = true;
        try
        {
            var updated = await Task.Run(() => Wallpaper.Read(current.Keys.ToArray())
                .Where(wallpaper =>
                {
                    var previous = current[wallpaper.Display];
                    return previous.LastWallpaper != wallpaper || observedAt >= previous.NextWallpaperRetry;
                })
                .Select(wallpaper => (Wallpaper: wallpaper, Characters: CharacterField.Build(wallpaper))).ToArray());
            if (exiting || !sessionActive || configuration.Total == 0) return;
            var appliedAt = uptime.Elapsed.TotalSeconds;
            foreach (var (wallpaper, characters) in updated)
            {
                var surface = surfaces.FirstOrDefault(surface => surface.Display == wallpaper.Display);
                surface?.SetWallpaper(wallpaper, characters, appliedAt);
            }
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
            if (!exiting)
            {
                AdjustClock();
                ReportStatus();
            }
        }
    }

    private void ReportVisibility()
    {
        var foreground = Native.GetForegroundWindow();
        Native.Rect frame = default;
        var coveringWindow = layer != null && !layer.Contains(foreground)
                             && Native.TryGetOpaqueWindowBounds(foreground, out frame);
        var maximized = coveringWindow && Native.IsZoomed(foreground);
        foreach (var surface in surfaces)
        {
            var bounds = surface.Display.Bounds;
            var workArea = maximized ? Screen.FromRectangle(bounds).WorkingArea : bounds;
            surface.SetCovered(coveringWindow && DesktopCoverage.IsCovered(bounds, workArea, frame.Bounds, maximized));
        }
    }

    private void AdjustClock()
    {
        var now = uptime.Elapsed.TotalSeconds;
        var rate = !sessionActive || paused || configuration.Total == 0 ? 0
            : surfaces.Where(surface => surface.CanAnimate(now))
                      .Select(surface => surface.Display.RefreshRate)
                      .DefaultIfEmpty(0).Max();
        frameClock.SetRate(Math.Clamp(rate, 0, 240));
    }

    private void PaintFrame()
    {
        if (exiting || !sessionActive || paused || configuration.Total == 0 || layer == null) return;
        var now = uptime.Elapsed.TotalSeconds;
        Point? cursor = configuration.CursorAvoidance && Native.GetCursorPos(out var point)
                     && layer.Contains(Native.WindowFromPoint(point)) ? new Point(point.X, point.Y) : null;
        var needsRetry = false;
        foreach (var surface in surfaces)
        {
            if (!surface.CanAnimate(now)) continue;
            surface.Render(renderer, now, cursor, animated: true);
            needsRetry |= !surface.Presenting;
        }
        if (needsRetry) AdjustClock();
    }

    private void DrawStill()
    {
        if (!sessionActive) return;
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
            SystemEvents.SessionSwitch -= SessionChanged;
            settingsListener.Unregister(null);
            update.Stop();
            SaveSettings();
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

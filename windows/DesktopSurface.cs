using System.ComponentModel;
using System.Numerics;

namespace DesktopSharks;

internal sealed class DesktopSurface(DesktopDisplay display, DesktopLayer layer) : IDisposable
{
    private readonly SchoolMotion school = new(new Vector2(display.Bounds.Width, display.Bounds.Height), display.Scale);
    private readonly Dictionary<int, SpriteWindow> windows = [];
    private readonly List<SwimmingShark> stacking = new(SchoolConfiguration.Capacity);
    private readonly List<int> lastOrder = new(SchoolConfiguration.Capacity);
    private double next, last, sampleStart, measuredAt, retryAt;
    private int frames, fps;
    private Viewpoint view;
    private CharacterField? wallpaperCharacters;

    public DesktopDisplay Display { get; } = display;
    public Wallpaper? LastWallpaper { get; private set; }
    public double NextWallpaperRetry { get; private set; } = double.PositiveInfinity;
    public string WallpaperStatus => wallpaperCharacters?.Status ?? "正在读取壁纸";
    public bool Covered { get; private set; }
    public bool Presenting { get; private set; } = true;

    public void Apply(SchoolConfiguration settings, bool initial = false)
    {
        view = settings.Viewpoint;
        school.Apply(settings, initial);
        foreach (var id in windows.Keys.ToArray())
        {
            if (school.Sharks.Any(shark => shark.Id == id)) continue;
            windows[id].Dispose();
            windows.Remove(id);
        }
        if (school.Sharks.Count == 0)
        {
            wallpaperCharacters = null;
            LastWallpaper = null;
            NextWallpaperRetry = double.PositiveInfinity;
            ResetAnimationTiming();
        }
    }

    public void SetCovered(bool covered)
    {
        if (Covered == covered) return;
        Covered = covered;
        ResetAnimationTiming();
    }

    public void ResetAnimationTiming()
    {
        next = last = sampleStart = measuredAt = 0;
        frames = 0;
    }

    public void SetWallpaper(Wallpaper wallpaper, CharacterField characters, double now)
    {
        LastWallpaper = wallpaper;
        NextWallpaperRetry = characters.Retry ? now + 30 : double.PositiveInfinity;
        wallpaperCharacters = characters;
    }

    public bool CanAnimate(double now) => !Covered && wallpaperCharacters != null && now >= retryAt;

    public int? FramesPerSecond(double now) => now - measuredAt < 2.5 && measuredAt > 0 ? fps : null;

    public void Render(SharkRenderer renderer, double now, Point? pointer, bool animated)
    {
        if (wallpaperCharacters == null || school.Sharks.Count == 0 || (animated && now < retryAt)) return;
        var interval = 1.0 / Math.Clamp(Display.RefreshRate, 1, 240);
        if (animated)
        {
            if (now + .00025 < next) return;
            next = Math.Max(next + interval, now);
            Vector2? cursor = pointer is { } position && Display.Bounds.Contains(position)
                ? new Vector2(position.X - Display.Bounds.X, position.Y - Display.Bounds.Y) : null;
            school.Advance(last > 0 ? (float)(now - last) : (float)interval, cursor);
            last = now;
        }
        else
        {
            ResetAnimationTiming();
        }

        foreach (var shark in school.Sharks)
        {
            if (windows.TryGetValue(shark.Id, out var sprite) && sprite.IsValid) continue;
            sprite?.Dispose();
            windows[shark.Id] = new SpriteWindow(layer);
            lastOrder.Clear();
        }

        UpdateStacking();
        Presenting = true;
        try
        {
            foreach (var shark in school.Sharks)
            {
                var sprite = windows[shark.Id];
                if (!renderer.Render(sprite, shark, school.Length(shark), view, wallpaperCharacters, Display.Bounds))
                {
                    sprite.Hide();
                    Presenting = false;
                }
            }
        }
        catch (Win32Exception)
        {
            foreach (var sprite in windows.Values) sprite.Hide();
            Presenting = false;
        }
        if (!Presenting) retryAt = now + 1;

        if (!animated) return;
        if (Presenting) ++frames;
        if (sampleStart == 0) sampleStart = now;
        if (now - sampleStart >= 1)
        {
            fps = Math.Min(Display.RefreshRate, (int)Math.Round(frames / (now - sampleStart)));
            frames = 0;
            sampleStart = measuredAt = now;
        }
    }

    private void UpdateStacking()
    {
        stacking.Clear();
        stacking.AddRange(school.Sharks);
        stacking.Sort(static (first, second) => first.Depth.CompareTo(second.Depth));
        var unchanged = lastOrder.Count == stacking.Count;
        for (var i = 0; unchanged && i < stacking.Count; ++i)
            unchanged = lastOrder[i] == stacking[i].Id;
        if (unchanged) return;

        var after = layer.InsertAfter;
        lastOrder.Clear();
        foreach (var shark in stacking)
        {
            var window = windows[shark.Id];
            if (!window.IsValid) continue;
            if (Native.SetWindowPos(window.Handle, after, 0, 0, 0, 0,
                                    Native.NoActivate | Native.NoSize | Native.NoMove))
            {
                after = window.Handle;
                lastOrder.Add(shark.Id);
            }
        }
    }

    public void Dispose()
    {
        foreach (var sprite in windows.Values) sprite.Dispose();
        windows.Clear();
    }
}

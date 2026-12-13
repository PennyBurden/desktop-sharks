using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace DesktopSharks;

internal enum WallpaperPosition { Center, Tile, Stretch, Fit, Fill, Span }

internal sealed record Wallpaper(DesktopDisplay Display, Rectangle Desktop, Color Background,
                                 WallpaperPosition Position, string? FileName, long Modified)
{
    public static Wallpaper[] Read(DesktopDisplay[] displays)
    {
        if (displays.Length == 0) return [];
        var desktop = displays.Select(display => display.Bounds).Aggregate(Rectangle.Union);
        var color = SystemColors.Desktop;
        var position = WallpaperPosition.Fill;
        var paths = new Dictionary<Rectangle, string?>();
        var desktopWallpaper = new Guid("C2CF3110-460E-4FC1-B9D0-8A1C0C9CC4BD");
        object? instance = null;
        try
        {
            instance = Activator.CreateInstance(Type.GetTypeFromCLSID(desktopWallpaper, throwOnError: true)!);
            if (instance is IDesktopWallpaper provider)
            {
                if (provider.GetBackgroundColor(out var rgb) >= 0)
                    color = Color.FromArgb((byte)rgb, (byte)(rgb >> 8), (byte)(rgb >> 16));
                if (provider.GetPosition(out var mode) >= 0 && Enum.IsDefined(mode))
                    position = mode;
                if (provider.GetMonitorDevicePathCount(out var count) >= 0)
                {
                    for (uint i = 0; i < count; ++i)
                    {
                        if (provider.GetMonitorDevicePathAt(i, out var monitor) != 0 || string.IsNullOrEmpty(monitor))
                            continue;
                        if (provider.GetMonitorRect(monitor, out var bounds) != 0) continue;
                        if (provider.GetWallpaper(monitor, out var file) >= 0)
                            paths[bounds.Bounds] = file;
                    }
                }
                if (paths.Count == 0 && provider.GetWallpaper(null, out var shared) == 0)
                {
                    foreach (var display in displays)
                        paths[display.Bounds] = shared;
                }
            }
        }
        catch (COMException) { }
        finally
        {
            if (instance != null && Marshal.IsComObject(instance))
                Marshal.ReleaseComObject(instance);
        }

        return displays.Select(display =>
        {
            paths.TryGetValue(display.Bounds, out var file);
            if (string.IsNullOrWhiteSpace(file) || !Path.IsPathFullyQualified(file)
                || file.StartsWith(@"\\", StringComparison.Ordinal))
                file = null;
            return new Wallpaper(display, desktop, color, position, file,
                                 file == null ? 0 : File.GetLastWriteTimeUtc(file).Ticks);
        }).ToArray();
    }

    [ComImport, Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDesktopWallpaper
    {
        [PreserveSig] int SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string? monitor,
                                       [MarshalAs(UnmanagedType.LPWStr)] string file);
        [PreserveSig] int GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string? monitor,
                                       [MarshalAs(UnmanagedType.LPWStr)] out string? file);
        [PreserveSig] int GetMonitorDevicePathAt(uint index, [MarshalAs(UnmanagedType.LPWStr)] out string? monitor);
        [PreserveSig] int GetMonitorDevicePathCount(out uint count);
        [PreserveSig] int GetMonitorRect([MarshalAs(UnmanagedType.LPWStr)] string monitor, out Native.Rect bounds);
        [PreserveSig] int SetBackgroundColor(uint color);
        [PreserveSig] int GetBackgroundColor(out uint color);
        [PreserveSig] int SetPosition(WallpaperPosition position);
        [PreserveSig] int GetPosition(out WallpaperPosition position);
    }
}

internal sealed class WallpaperBrightness
{
    private static readonly float[] LinearComponents = Enumerable.Range(0, 256).Select(i =>
    {
        var component = i / 255f;
        return component <= .04045f ? component / 12.92f : MathF.Pow((component + .055f) / 1.055f, 2.4f);
    }).ToArray();

    private readonly float[] luminance;
    private readonly int width, height;
    public bool UsesImage { get; }
    public bool UsesFallback { get; }

    public unsafe WallpaperBrightness(Wallpaper wallpaper)
    {
        var bounds = wallpaper.Display.Bounds;
        var shrink = 320f / Math.Max(bounds.Width, bounds.Height);
        width = Math.Max(1, (int)MathF.Round(bounds.Width * shrink));
        height = Math.Max(1, (int)MathF.Round(bounds.Height * shrink));
        using var bitmap = new Bitmap(width, height, PixelFormat.Format32bppArgb);
        using (var graphics = Graphics.FromImage(bitmap))
        {
            graphics.Clear(wallpaper.Background);
            if (wallpaper.FileName != null)
            {
                try
                {
                    using var image = Image.FromFile(wallpaper.FileName);
                    ApplyOrientation(image);
                    DrawWallpaper(image, graphics, wallpaper);
                    UsesImage = true;
                }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException
                                               or ArgumentException or ExternalException or OutOfMemoryException)
                {
                    UsesFallback = true;
                }
            }
        }

        luminance = new float[width * height];
        var bits = bitmap.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.ReadOnly, bitmap.PixelFormat);
        try
        {
            for (var row = 0; row < height; ++row)
            {
                var pixels = (byte*)bits.Scan0 + row * bits.Stride;
                for (var col = 0; col < width; ++col)
                    luminance[row * width + col] = RelativeLuminance(pixels[col * 4 + 2], pixels[col * 4 + 1],
                                                                    pixels[col * 4]);
            }
        }
        finally { bitmap.UnlockBits(bits); }
    }

    public static float RelativeLuminance(byte red, byte green, byte blue) =>
        .2126f * LinearComponents[red] + .7152f * LinearComponents[green] + .0722f * LinearComponents[blue];

    public float At(float x, float y)
    {
        var px = Math.Clamp(x, 0, 1) * (width - 1);
        var py = Math.Clamp(y, 0, 1) * (height - 1);
        var left = (int)px;
        var top = (int)py;
        var right = Math.Min(left + 1, width - 1);
        var bottom = Math.Min(top + 1, height - 1);
        var upper = luminance[top * width + left] * (1 - px + left) + luminance[top * width + right] * (px - left);
        var lower = luminance[bottom * width + left] * (1 - px + left)
                    + luminance[bottom * width + right] * (px - left);
        return upper * (1 - py + top) + lower * (py - top);
    }

    private void DrawWallpaper(Image image, Graphics graphics, Wallpaper wallpaper)
    {
        var monitor = wallpaper.Display.Bounds;
        var scaleX = (float)width / monitor.Width;
        var scaleY = (float)height / monitor.Height;
        graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        if (wallpaper.Position == WallpaperPosition.Tile)
        {
            using var brush = new TextureBrush(image, WrapMode.Tile);
            brush.ScaleTransform(scaleX, scaleY);
            graphics.FillRectangle(brush, 0, 0, width, height);
            return;
        }
        var anchor = wallpaper.Position == WallpaperPosition.Span ? wallpaper.Desktop : monitor;
        var sx = (float)anchor.Width / image.Width;
        var sy = (float)anchor.Height / image.Height;
        if (wallpaper.Position != WallpaperPosition.Stretch)
        {
            sx = sy = wallpaper.Position switch
            {
                WallpaperPosition.Center => 1,
                WallpaperPosition.Fit => MathF.Min(sx, sy),
                _ => MathF.Max(sx, sy)
            };
        }
        var pictureWidth = image.Width * sx;
        var pictureHeight = image.Height * sy;
        var x = anchor.Left - monitor.Left + (anchor.Width - pictureWidth) * .5f;
        var y = anchor.Top - monitor.Top + (anchor.Height - pictureHeight) * .5f;
        graphics.DrawImage(image, new RectangleF(x * scaleX, y * scaleY, pictureWidth * scaleX, pictureHeight * scaleY));
    }

    private static void ApplyOrientation(Image image)
    {
        const int orientation = 0x0112;
        if (!image.PropertyIdList.Contains(orientation)) return;
        var field = image.GetPropertyItem(orientation)?.Value;
        if (field is not { Length: >= 2 }) return;
        var rotation = BitConverter.ToUInt16(field) switch
        {
            2 => RotateFlipType.RotateNoneFlipX,
            3 => RotateFlipType.Rotate180FlipNone,
            4 => RotateFlipType.Rotate180FlipX,
            5 => RotateFlipType.Rotate90FlipX,
            6 => RotateFlipType.Rotate90FlipNone,
            7 => RotateFlipType.Rotate270FlipX,
            8 => RotateFlipType.Rotate270FlipNone,
            _ => RotateFlipType.RotateNoneFlipNone
        };
        if (rotation != RotateFlipType.RotateNoneFlipNone)
            image.RotateFlip(rotation);
    }
}

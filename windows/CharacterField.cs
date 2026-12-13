using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace DesktopSharks;

internal sealed record CharacterField(uint[] Pixels, int Width, string Status, bool Retry)
{
    public static CharacterField Build(Wallpaper wallpaper)
    {
        var display = wallpaper.Display;
        var brightness = new WallpaperBrightness(wallpaper);
        var bounds = display.Bounds;
        var columnWidth = Math.Max(4, (int)MathF.Round(5.5f * display.Scale));
        var rowHeight = Math.Max(6, (int)MathF.Round(8.5f * display.Scale));
        var result = GC.AllocateUninitializedArray<uint>(checked(bounds.Width * bounds.Height));
        var tiles = new Dictionary<char, (uint[] White, uint[] Black)>();
        using var font = new Font("Consolas", 8.1f * display.Scale, FontStyle.Regular, GraphicsUnit.Pixel);
        foreach (var character in DesktopCharacters.Alphabet.Distinct())
        {
            var stroke = (brightness.UsesImage ? .48f : .90f) * display.Scale;
            tiles[character] = (Tile(character, font, true, stroke, columnWidth, rowHeight),
                                Tile(character, font, false, stroke, columnWidth, rowHeight));
        }

        var firstColumn = DesktopCharacters.FloorDivide(bounds.Left, columnWidth);
        var firstRow = DesktopCharacters.FloorDivide(bounds.Top, rowHeight);
        for (var row = firstRow; row * rowHeight < bounds.Bottom; ++row)
        {
            var y = row * rowHeight - bounds.Top;
            var upper = Math.Max(y, 0);
            var lower = Math.Min(y + rowHeight, bounds.Height);
            for (var column = firstColumn; column * columnWidth < bounds.Right; ++column)
            {
                var x = column * columnWidth - bounds.Left;
                var left = Math.Max(x, 0);
                var right = Math.Min(x + columnWidth, bounds.Width);
                var sample = brightness.At((x + columnWidth * .5f) / bounds.Width,
                                           (y + rowHeight * .5f) / bounds.Height);
                var versions = tiles[DesktopCharacters.At(column, row)];
                // Black and white have equal contrast at relative luminance 0.179.
                var tile = sample < .179f ? versions.White : versions.Black;
                for (var dy = upper; dy < lower; ++dy)
                    Array.Copy(tile, (dy - y) * columnWidth + left - x, result, dy * bounds.Width + left, right - left);
            }
        }
        return new CharacterField(result, bounds.Width,
            brightness.UsesImage ? "按壁纸图像取色" : "按系统桌面底色取色", brightness.UsesFallback);
    }

    private static unsafe uint[] Tile(char character, Font font, bool white, float stroke, int width, int height)
    {
        using var bitmap = new Bitmap(width, height, PixelFormat.Format32bppPArgb);
        using (var graphics = Graphics.FromImage(bitmap))
        using (var path = new GraphicsPath())
        using (var outline = new Pen(white ? Color.FromArgb(170, 5, 9, 14) : Color.FromArgb(165, 255, 255, 255), stroke))
        using (var ink = new SolidBrush(white ? Color.White : Color.FromArgb(6, 6, 6)))
        {
            graphics.SmoothingMode = SmoothingMode.AntiAlias;
            var family = font.FontFamily;
            var baseline = height * .83f - font.Size * family.GetCellAscent(font.Style) / family.GetEmHeight(font.Style);
            path.AddString(character.ToString(), family, (int)font.Style, font.Size,
                           new PointF(width * .035f, baseline), StringFormat.GenericTypographic);
            outline.LineJoin = LineJoin.Round;
            graphics.DrawPath(outline, path);
            graphics.FillPath(ink, path);
        }
        var result = new uint[width * height];
        var bits = bitmap.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.ReadOnly, bitmap.PixelFormat);
        try
        {
            for (var row = 0; row < height; ++row)
                new ReadOnlySpan<uint>((byte*)bits.Scan0 + row * bits.Stride, width)
                    .CopyTo(result.AsSpan(row * width, width));
        }
        finally { bitmap.UnlockBits(bits); }
        return result;
    }
}

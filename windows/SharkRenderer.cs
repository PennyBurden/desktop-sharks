using System.ComponentModel;

namespace DesktopSharks;

internal sealed class SharkRenderer(MaskAtlas atlas) : IDisposable
{
    private readonly LayeredBitmap bitmap = new();

    public unsafe bool Render(SpriteWindow window, SwimmingShark shark, float length, Viewpoint view,
                              CharacterField field, Rectangle display)
    {
        MaskPose main, end = default;
        if (view == Viewpoint.Overhead)
        {
            main = new MaskPose(shark, MaskAtlas.Projection.Overhead, length, length, shark.Heading, 1);
        }
        else
        {
            var (vertical, horizontal) = MathF.SinCos(shark.Heading);
            var reach = MathF.Abs(horizontal);
            var progress = Math.Clamp((reach - .10f) / .58f, 0, 1);
            var side = progress * progress * (3 - 2 * progress);
            var facing = horizontal < 0 ? -1 : 1;
            var bank = vertical * .19f;
            main = new MaskPose(shark, MaskAtlas.Projection.Profile, (.44f + .56f * reach) * length * facing,
                                length, bank * facing, side);
            if (side < 1)
                end = new MaskPose(shark, vertical < 0 ? MaskAtlas.Projection.Receding : MaskAtlas.Projection.Approaching,
                                   length, length, bank * .51f, 1 - side);
        }
        var visible = main.Visibility == 0 ? end.Bounds : main.Bounds;
        if (main.Visibility > 0 && end.Visibility > 0)
            visible = Rectangle.Union(visible, end.Bounds);
        visible.Intersect(new Rectangle(0, 0, display.Width, display.Height));
        if (visible.IsEmpty || visible.Width <= 0 || visible.Height <= 0)
        {
            window.Hide();
            return true;
        }

        bitmap.Fit(visible.Width, visible.Height);
        var depthOpacity = 1 - .245f * shark.Depth;
        var output = (uint*)bitmap.Pixels;
        var alpha = atlas.Alpha;
        fixed (uint* fieldPixels = field.Pixels)
        {
            for (var y = visible.Top; y < visible.Bottom; ++y)
            {
                var source = fieldPixels + y * field.Width;
                var target = output + (y - visible.Top) * bitmap.Stride;
                for (var x = visible.Left; x < visible.Right; ++x, ++target)
                {
                    var ink = source[x];
                    *target = 0;
                    if (ink == 0) continue;
                    var coverage = main.OpacityAt(x + .5f, y + .5f, alpha)
                                   + end.OpacityAt(x + .5f, y + .5f, alpha);
                    if (coverage < 1) continue;
                    *target = MultiplyAlpha(ink, (uint)(coverage * depthOpacity));
                }
            }
        }
        visible.Offset(display.Location);
        return window.Present(bitmap.DeviceContext, visible);
    }

    internal static uint MultiplyAlpha(uint pixel, uint opacity)
    {
        var factor = opacity + 1;
        var redBlue = (((pixel & 0x00ff00ffu) * factor) >> 8) & 0x00ff00ffu;
        var alphaGreen = (((pixel >> 8) & 0x00ff00ffu) * factor) & 0xff00ff00u;
        return redBlue | alphaGreen;
    }

    public void Dispose() => bitmap.Dispose();
}

internal sealed class SpriteWindow(DesktopLayer layer) : IDisposable
{
    private readonly nint handle = Native.CreateWindowEx(
        0x00080000 | 0x00000020 | 0x08000000 | 0x00000080, "STATIC", "",
        0x40000000, 0, 0, 1, 1, layer.Parent, 0, 0, 0);
    private Rectangle position;
    private bool showing;
    public nint Handle => handle;
    public bool IsValid => handle != 0 && Native.IsWindow(handle);

    public bool Present(nint source, Rectangle screenBounds)
    {
        if (!IsValid) return false;
        if (screenBounds != position)
        {
            var point = new Native.Point(screenBounds.Left, screenBounds.Top);
            if (!Native.ScreenToClient(layer.Parent, ref point)
                || !Native.SetWindowPos(handle, 0, point.X, point.Y, screenBounds.Width, screenBounds.Height,
                                        Native.NoActivate | Native.NoZOrder))
                return false;
            position = screenBounds;
        }
        if (!Native.UpdateLayeredWindow(handle, 0, 0, new Native.Size(position.Width, position.Height),
                                        source, new Native.Point(0, 0), 0, new Native.Blend(), 2))
            return false;
        if (!showing)
        {
            const uint showWindow = 0x0040;
            if (!Native.SetWindowPos(handle, 0, 0, 0, 0, 0,
                                     Native.NoActivate | Native.NoZOrder | Native.NoMove | Native.NoSize | showWindow))
                return false;
            showing = true;
        }
        return true;
    }

    public void Hide()
    {
        if (!showing) return;
        Native.ShowWindow(handle, 0);
        showing = false;
    }

    public void Dispose()
    {
        if (IsValid) Native.DestroyWindow(handle);
    }
}

internal sealed class LayeredBitmap : IDisposable
{
    private nint context, bitmap, original;
    private int height;
    public nint DeviceContext => context;
    public nint Pixels { get; private set; }
    public int Stride { get; private set; }

    public void Fit(int width, int requiredHeight)
    {
        if (width <= Stride && requiredHeight <= height) return;
        if (context == 0)
        {
            context = Native.CreateCompatibleDC(0);
            if (context == 0) throw new Win32Exception();
        }
        var stride = Math.Max(Stride, (width + 31) & ~31);
        var rows = Math.Max(height, (requiredHeight + 31) & ~31);
        var info = new Native.BitmapInfo { Size = 40, Width = stride, Height = -rows, Planes = 1, BitsPerPixel = 32 };
        var replacement = Native.CreateDIBSection(context, in info, 0, out var pixels, 0, 0);
        if (replacement == 0) throw new Win32Exception();
        var previous = Native.SelectObject(context, replacement);
        if (previous == 0 || previous == -1)
        {
            Native.DeleteObject(replacement);
            throw new Win32Exception();
        }
        if (bitmap == 0) original = previous;
        else Native.DeleteObject(bitmap);
        bitmap = replacement;
        Pixels = pixels;
        Stride = stride;
        height = rows;
    }

    public void Dispose()
    {
        if (context == 0) return;
        if (original != 0) Native.SelectObject(context, original);
        if (bitmap != 0) Native.DeleteObject(bitmap);
        Native.DeleteDC(context);
        context = 0;
    }
}

using System.Drawing;

namespace DesktopSharks;

internal static class DesktopCoverage
{
    public static bool IsCovered(Rectangle display, Rectangle workArea, Rectangle foreground, bool maximized)
    {
        var target = maximized && workArea.Width > 0 && workArea.Height > 0 ? workArea : display;
        const int borderTolerance = 2;
        return foreground.Width > 0 && foreground.Height > 0
            && foreground.Left <= target.Left + borderTolerance && foreground.Top <= target.Top + borderTolerance
            && foreground.Right >= target.Right - borderTolerance && foreground.Bottom >= target.Bottom - borderTolerance;
    }
}

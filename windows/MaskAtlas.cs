using System.Drawing;
using System.IO.Compression;

namespace DesktopSharks;

internal sealed class MaskAtlas
{
    internal const int Width = 384;
    internal const int Height = 201;
    internal const int Poses = 18;
    internal const int Area = Width * Height;
    internal const int FramesPerSpecies = 2 * Poses + 2;
    internal enum Projection { Overhead, Profile, Approaching, Receding }

    internal byte[] Alpha { get; }

    public MaskAtlas() : this(typeof(MaskAtlas).Assembly.GetManifestResourceStream("SharkMasks.bin.gz")
                             ?? throw new InvalidDataException("The shark artwork is missing.")) { }

    internal MaskAtlas(Stream source)
    {
        using var stream = new GZipStream(source, CompressionMode.Decompress);
        Alpha = GC.AllocateUninitializedArray<byte>(Area * FramesPerSpecies * SharkSpecies.All.Length);
        stream.ReadExactly(Alpha);
        if (stream.ReadByte() != -1)
            throw new InvalidDataException("The shark artwork contains unexpected frames.");
    }

    public static int Offset(Species species, Projection view, int frame)
    {
        var start = view switch
        {
            Projection.Overhead => frame,
            Projection.Profile => Poses + frame,
            Projection.Approaching => 2 * Poses,
            Projection.Receding => 2 * Poses + 1,
            _ => throw new ArgumentOutOfRangeException(nameof(view))
        };
        return ((int)species * FramesPerSpecies + start) * Area;
    }
}

internal readonly struct MaskPose
{
    private readonly float uOffset, vOffset, uX, uY, vX, vY;
    private readonly int first, second;
    private readonly float phaseMix;

    public Rectangle Bounds { get; }
    public float Visibility { get; }

    public MaskPose(SwimmingShark shark, MaskAtlas.Projection view, float width, float heightScale,
                    float angle, float visibility)
    {
        var sx = width / MaskAtlas.Width;
        var sy = heightScale / MaskAtlas.Width;
        var (sin, cos) = MathF.SinCos(angle);
        (uX, uY, vX, vY) = (cos / sx, sin / sx, -sin / sy, cos / sy);
        uOffset = MaskAtlas.Width * .5f - shark.Position.X * uX - shark.Position.Y * uY;
        vOffset = MaskAtlas.Height * .5f - shark.Position.X * vX - shark.Position.Y * vY;

        var halfWidth = MathF.Abs(width) * .5f;
        var halfHeight = heightScale * MaskAtlas.Height / MaskAtlas.Width * .5f;
        var rx = MathF.Abs(cos) * halfWidth + MathF.Abs(sin) * halfHeight;
        var ry = MathF.Abs(sin) * halfWidth + MathF.Abs(cos) * halfHeight;
        var center = shark.Position;
        Bounds = Rectangle.FromLTRB((int)MathF.Floor(center.X - rx), (int)MathF.Floor(center.Y - ry),
                                    (int)MathF.Ceiling(center.X + rx), (int)MathF.Ceiling(center.Y + ry));
        Visibility = visibility;

        var phaseIndex = shark.Phase * MaskAtlas.Poses;
        var frame = Math.Min((int)phaseIndex, MaskAtlas.Poses - 1);
        first = MaskAtlas.Offset(shark.Species, view, frame);
        second = MaskAtlas.Offset(shark.Species, view, (frame + 1) % MaskAtlas.Poses);
        phaseMix = first == second ? 0 : phaseIndex - frame;
    }

    public float OpacityAt(float x, float y, byte[] alpha)
    {
        if (Visibility == 0) return 0;
        var u = x * uX + y * uY + uOffset;
        var v = x * vX + y * vY + vOffset;
        if (u < 0 || v < 0 || u >= MaskAtlas.Width || v >= MaskAtlas.Height) return 0;
        var at = (int)v * MaskAtlas.Width + (int)u;
        var near = alpha[first + at];
        return (near + (alpha[second + at] - near) * phaseMix) * Visibility;
    }
}

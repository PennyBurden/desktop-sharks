namespace DesktopSharks;

internal static class DesktopCharacters
{
    internal const string Alphabet = "..:::-==++**#%%@/|$02356789ABCDEFHJKMRSUWXY";

    public static char At(int column, int row)
    {
        unchecked
        {
            var value = (uint)column * 0x9E3779B1u;
            value ^= (uint)row * 0x85EBCA77u;
            value ^= value >> 16;
            value *= 0x7FEB352Du;
            value ^= value >> 15;
            value *= 0x846CA68Bu;
            value ^= value >> 16;
            return Alphabet[(int)(value % (uint)Alphabet.Length)];
        }
    }

    internal static int FloorDivide(int value, int divisor) =>
        value / divisor - (value % divisor < 0 ? 1 : 0);
}

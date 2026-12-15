using System.Text.Json;
using System.Text.Json.Serialization;

namespace DesktopSharks;

internal enum Species { Hammerhead, White, Whale, Thresher }
internal enum Viewpoint { Overhead, Profile }

internal static class SharkSpecies
{
    public static readonly Species[] All = Enum.GetValues<Species>();

    public static string Title(this Species species) => species switch
    {
        Species.Hammerhead => "锤头鲨",
        Species.White => "大白鲨",
        Species.Whale => "鲸鲨",
        Species.Thresher => "长尾鲨",
        _ => throw new ArgumentOutOfRangeException(nameof(species))
    };
}

internal sealed class SchoolConfiguration
{
    public const int Capacity = 48;
    public const int Smallest = 40;
    public const int Largest = 180;

    public int[] Counts { get; set; } = [1, 1, 1, 1];
    public int[] Sizes { get; set; } = [100, 100, 100, 100];
    public Viewpoint Viewpoint { get; set; }
    public bool CursorAvoidance { get; set; } = true;

    [JsonIgnore]
    public int Total => Counts.Sum();

    internal void Validate()
    {
        var remaining = Capacity;
        var counts = new int[SharkSpecies.All.Length];
        var sizes = new int[counts.Length];
        for (var i = 0; i < counts.Length; ++i)
        {
            counts[i] = Math.Clamp(Counts != null && i < Counts.Length ? Counts[i] : 1, 0, remaining);
            sizes[i] = Math.Clamp(Sizes != null && i < Sizes.Length ? Sizes[i] : 100, Smallest, Largest);
            remaining -= counts[i];
        }
        Counts = counts;
        Sizes = sizes;
        if (!Enum.IsDefined(Viewpoint))
            Viewpoint = Viewpoint.Overhead;
    }
}

internal sealed class SettingsStore(string path)
{
    public static SettingsStore ForCurrentUser() => new(Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DesktopSharks", "settings.json"));

    public bool HasSavedSettings => File.Exists(path);

    public SchoolConfiguration Load()
    {
        try
        {
            var settings = JsonSerializer.Deserialize<SchoolConfiguration>(File.ReadAllBytes(path));
            if (settings != null)
            {
                settings.Validate();
                return settings;
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or JsonException) { }
        return new SchoolConfiguration();
    }

    public bool Save(SchoolConfiguration settings)
    {
        var partial = path + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllBytes(partial, JsonSerializer.SerializeToUtf8Bytes(settings));
            File.Move(partial, path, overwrite: true);
            return true;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            return false;
        }
    }
}

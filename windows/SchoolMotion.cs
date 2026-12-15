using System.Numerics;

namespace DesktopSharks;

internal readonly record struct SwimmingStyle(float Length, float Cruise, float Beats, float Turn)
{
    public static SwimmingStyle For(Species species) => species switch
    {
        Species.Hammerhead => new(1.02f, 1, .96f, 1.16f),
        Species.White => new(.99f, 1.08f, .88f, .91f),
        Species.Whale => new(1.16f, .69f, .63f, .67f),
        Species.Thresher => new(.98f, 1.15f, 1.1f, 1.07f),
        _ => throw new ArgumentOutOfRangeException(nameof(species))
    };
}

internal sealed class SwimmingShark(int id, Species species, float sizeVariation, float restingDepth, float depthPhase)
{
    public int Id { get; } = id;
    public Species Species { get; } = species;
    public SwimmingStyle Style { get; } = SwimmingStyle.For(species);
    public float RestingDepth { get; } = restingDepth;
    public float DepthPhase { get; } = depthPhase;
    public Vector2 Position;
    public float Heading, WanderHeading, Speed, Phase, Depth, Alarm, TurnRate;
    public float EscapeHeading, SizeMultiplier = 1;
    public double NextWander, EscapeEnds, NextStartle;
    public bool NearCursor;

    public float Length(Vector2 size, float dpi)
    {
        var nominal = Math.Clamp(MathF.Min(size.X * .222f, size.Y * .38f), 133 * dpi, 375 * dpi);
        return nominal * Style.Length * sizeVariation * (1.15f - .62f * Depth) * SizeMultiplier;
    }
}

internal sealed class SchoolMotion(Vector2 size, float dpi)
{
    private readonly record struct Chase(int Follower, int Leader, double End);
    private readonly List<SwimmingShark> sharks = [];
    private readonly float[] lengths = new float[SchoolConfiguration.Capacity];
    private readonly float[] depths = new float[SchoolConfiguration.Capacity];
    private readonly Vector2[] predicted = new Vector2[SchoolConfiguration.Capacity];
    private int nextId;
    private double elapsed, nextChase = 11;
    private Chase? chase;
    private bool reactsToCursor;

    public IReadOnlyList<SwimmingShark> Sharks => sharks;
    public float Length(SwimmingShark shark) => shark.Length(size, dpi);
    private float Cruise => Math.Clamp(size.Y * .057f, 31 * dpi, 73 * dpi);

    public void Apply(SchoolConfiguration configuration, bool initial = false)
    {
        reactsToCursor = configuration.CursorAvoidance;
        foreach (var species in SharkSpecies.All)
        {
            var existing = sharks.Count(shark => shark.Species == species);
            var desired = configuration.Counts[(int)species];
            for (var i = existing; i < desired; ++i)
                sharks.Add(Spawn(species, initial && i == 0));
            for (var i = existing; i > desired; --i)
                sharks.RemoveAt(sharks.FindLastIndex(shark => shark.Species == species));
        }
        foreach (var shark in sharks)
        {
            shark.SizeMultiplier = configuration.Sizes[(int)shark.Species] / 100f;
            if (!reactsToCursor)
            {
                shark.EscapeEnds = 0;
                shark.Alarm = 0;
                shark.NearCursor = false;
            }
        }
        if (chase is { } current && (!sharks.Exists(shark => shark.Id == current.Follower)
                                    || !sharks.Exists(shark => shark.Id == current.Leader)))
            chase = null;
    }

    public void Advance(float seconds, Vector2? cursor)
    {
        var dt = Math.Clamp(seconds, 0, .07f);
        if (dt == 0 || sharks.Count == 0) return;
        elapsed += dt;
        UpdateChase();
        var leader = chase is { } current ? sharks.FindIndex(shark => shark.Id == current.Leader) : -1;
        var span = MathF.Min(size.X, size.Y);
        for (var i = 0; i < sharks.Count; ++i)
        {
            var shark = sharks[i];
            predicted[i] = shark.Position + Direction(shark.Heading) * (shark.Speed * .46f);
            lengths[i] = Length(shark);
            depths[i] = shark.Depth;
        }

        for (var i = 0; i < sharks.Count; ++i)
        {
            var shark = sharks[i];
            var facing = Direction(shark.Heading);
            var length = lengths[i];
            if (elapsed > shark.NextWander)
            {
                shark.WanderHeading = shark.Heading + RandomBetween(-.63f, .63f);
                shark.NextWander = elapsed + RandomBetween(2.8f, 7.6f);
            }
            var inset = MathF.Min(MathF.Max(length * .39f + Cruise * .73f, 55 * dpi), span * .22f);
            var edge = new Vector2(EdgePressure(predicted[i].X, size.X, inset),
                                   EdgePressure(predicted[i].Y, size.Y, inset));
            var course = Direction(shark.WanderHeading) * .77f + facing * .52f + edge * 2.82f;

            for (var other = 0; other < sharks.Count; ++other)
            {
                if (other == i) continue;
                var depthDifference = MathF.Abs(depths[i] - depths[other]);
                if (depthDifference >= .29f) continue;
                var offset = predicted[i] - predicted[other];
                var range = MathF.Min((length + lengths[other]) * .29f, span * .31f);
                var squared = offset.LengthSquared();
                if (squared <= .01f || squared >= range * range) continue;
                var distance = MathF.Sqrt(squared);
                var pressure = 1 - distance / range;
                course += offset * (2.9f * pressure * pressure * (1 - depthDifference / .29f) / distance);
            }

            if (reactsToCursor && cursor is { } point)
                Startle(shark, point, facing, length, edge);
            else
                shark.NearCursor = false;
            var escaping = elapsed < shark.EscapeEnds;
            if (escaping)
                course += Direction(shark.EscapeHeading) * 2.55f;

            var chasing = false;
            if (!escaping && shark.Alarm < .2f && leader >= 0 && chase?.Follower == shark.Id)
            {
                var offset = predicted[leader] - shark.Position;
                var distance = offset.Length();
                if (distance > (length + lengths[leader]) * .30f && distance < span * .73f)
                {
                    course += offset * (1.13f / distance);
                    chasing = true;
                }
            }

            shark.Alarm *= MathF.Exp(-dt * (escaping ? .66f : 2.35f));
            if (course.LengthSquared() > .0001f)
            {
                var desired = MathF.Atan2(course.Y, course.X);
                var delta = Angle(desired - shark.Heading);
                var limit = (.83f + 2.1f * shark.Alarm + .44f * edge.Length()) * shark.Style.Turn;
                var rate = Math.Clamp(delta * (escaping ? 4.55f : 2.56f), -limit, limit);
                shark.TurnRate += (rate - shark.TurnRate) * Approach(dt, escaping ? 15 : 6.4f);
                shark.Heading = Angle(shark.Heading + shark.TurnRate * dt);
                if (escaping || edge.LengthSquared() > .42f)
                    shark.WanderHeading += Angle(shark.Heading - shark.WanderHeading) * Approach(dt, 2.4f);
            }

            shark.Depth = Math.Clamp(shark.RestingDepth + .111f * (float)Math.Sin(shark.DepthPhase + elapsed * .22),
                                     .045f, .94f);
            var pulse = .068f * MathF.Sin(MathF.Tau * shark.Phase);
            var speed = Cruise * shark.Style.Cruise * (1.13f - .42f * shark.Depth)
                        * (1 + pulse + .92f * shark.Alarm + (chasing ? .33f : 0));
            shark.Speed += (speed - shark.Speed) * Approach(dt, escaping ? 8 : 2.8f);
            shark.Phase += dt * shark.Style.Beats * (1 + .60f * shark.Alarm + (chasing ? .12f : 0));
            shark.Phase -= MathF.Floor(shark.Phase);
            var margin = new Vector2(length * .55f);
            shark.Position = Vector2.Clamp(shark.Position + Direction(shark.Heading) * (shark.Speed * dt),
                                           -margin, size + margin);
        }
    }

    private void Startle(SwimmingShark shark, Vector2 cursor, Vector2 facing, float length, Vector2 edge)
    {
        var projection = Vector2.Dot(cursor - shark.Position, facing);
        var nearest = shark.Position + facing * Math.Clamp(projection, -.33f * length, .44f * length);
        var away = nearest - cursor;
        var distance = away.Length();
        var radius = Math.Clamp(19 * dpi + length * .135f, 28 * dpi, 83 * dpi);
        if (distance > radius * 1.48f) shark.NearCursor = false;
        if (distance >= radius || shark.NearCursor || elapsed < shark.NextStartle) return;
        var tangent = new Vector2(-facing.Y, facing.X);
        var side = Vector2.Dot(away, tangent);
        var turnSide = MathF.Abs(side) < dpi ? (shark.Id % 2 == 0 ? -1 : 1) : MathF.Sign(side);
        var flee = facing * .66f + tangent * (turnSide * 1.38f) + edge * 1.85f;
        shark.EscapeHeading = MathF.Atan2(flee.Y, flee.X);
        shark.EscapeEnds = elapsed + .58f;
        shark.NextStartle = elapsed + 1.65f;
        shark.NearCursor = true;
        shark.Alarm = MathF.Max(shark.Alarm, .78f + (1 - distance / radius) * .22f);
    }

    private SwimmingShark Spawn(Species species, bool featured)
    {
        Vector2 position;
        float heading, depth, scale;
        if (featured)
        {
            var pose = species switch
            {
                Species.Hammerhead => (.39f, .41f, -.41f, .13f),
                Species.White => (.76f, .68f, -2.78f, .47f),
                Species.Whale => (.69f, .19f, 2.87f, .60f),
                _ => (.20f, .72f, -.05f, .64f)
            };
            position = size * new Vector2(pose.Item1, pose.Item2);
            (heading, depth, scale) = (pose.Item3, pose.Item4, 1);
        }
        else
        {
            var along = RandomBetween(.13f, .87f);
            var inset = MathF.Min(size.X, size.Y) * .036f;
            position = Random.Shared.Next(4) switch
            {
                0 => new Vector2(-inset, size.Y * along),
                1 => new Vector2(size.X + inset, size.Y * along),
                2 => new Vector2(size.X * along, -inset),
                _ => new Vector2(size.X * along, size.Y + inset)
            };
            var towardsCenter = size * .5f - position;
            heading = MathF.Atan2(towardsCenter.Y, towardsCenter.X);
            depth = RandomBetween(.28f, .83f);
            scale = RandomBetween(.81f, 1.10f);
        }
        return new SwimmingShark(++nextId, species, scale, depth, RandomBetween(0, MathF.Tau))
        {
            Position = position, Heading = heading, WanderHeading = heading, Depth = depth,
            NextWander = elapsed + RandomBetween(3.3f, 5.9f), Phase = Random.Shared.NextSingle(),
            Speed = Cruise * SwimmingStyle.For(species).Cruise
        };
    }

    private void UpdateChase()
    {
        if (chase is { } current && elapsed >= current.End) chase = null;
        if (chase != null || elapsed < nextChase) return;
        nextChase = elapsed + RandomBetween(17, 32);
        var contenders = sharks.Where(shark => shark.Alarm < .12f && shark.Species != Species.Whale).ToArray();
        if (contenders.Length < 2) return;
        var follower = contenders[Random.Shared.Next(contenders.Length)];
        var span = MathF.Min(size.X, size.Y);
        var nearby = contenders.Where(shark =>
        {
            if (shark == follower || MathF.Abs(shark.Depth - follower.Depth) >= .27f) return false;
            var distance = Vector2.Distance(shark.Position, follower.Position);
            return distance < span * .67f && distance > span * .14f;
        }).ToArray();
        if (nearby.Length > 0)
            chase = new Chase(follower.Id, nearby[Random.Shared.Next(nearby.Length)].Id,
                              elapsed + RandomBetween(2.7f, 4.9f));
    }

    private static Vector2 Direction(float radians) => new(MathF.Cos(radians), MathF.Sin(radians));
    private static float Angle(float angle) => MathF.Atan2(MathF.Sin(angle), MathF.Cos(angle));
    private static float Approach(float dt, float rate) => 1 - MathF.Exp(-dt * rate);
    private static float RandomBetween(float min, float max) => min + (max - min) * Random.Shared.NextSingle();
    private static float EdgePressure(float position, float extent, float inset)
    {
        var low = MathF.Max(0, (inset - position) / inset);
        var high = MathF.Max(0, (position - extent + inset) / inset);
        return low * low - high * high;
    }
}

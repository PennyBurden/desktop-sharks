using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace DesktopSharks;

internal sealed class FrameClock : IDisposable
{
    private readonly Control dispatcher;
    private readonly Action paint;
    private readonly AutoResetEvent configurationChanged = new(false);
    private readonly ManualResetEvent stopping = new(false);
    private readonly Thread thread;
    private int rate;
    private int queued;

    public FrameClock(Control dispatcher, Action paint)
    {
        this.dispatcher = dispatcher;
        this.paint = paint;
        thread = new Thread(Run) { IsBackground = true, Name = "Desktop Sharks animation" };
        thread.Start();
    }

    public void SetRate(int framesPerSecond)
    {
        if (Interlocked.Exchange(ref rate, framesPerSecond) != framesPerSecond)
            configurationChanged.Set();
    }

    private void Run()
    {
        using var timer = new AutoResetEvent(false);
        const uint highResolution = 2;
        const uint timerRights = 0x1F0003;
        using var handle = CreateWaitableTimerEx(0, null, highResolution, timerRights);
        var signals = new WaitHandle[] { stopping, configurationChanged };
        WaitHandle[] timedSignals;
        if (!handle.IsInvalid)
        {
            timer.SafeWaitHandle = new SafeWaitHandle(handle.DangerousGetHandle(), ownsHandle: false);
            timedSignals = [stopping, configurationChanged, timer];
        }
        else
        {
            timedSignals = signals;
        }

        while (!stopping.WaitOne(0))
        {
            var activeRate = Volatile.Read(ref rate);
            if (activeRate == 0)
            {
                if (WaitHandle.WaitAny(signals) == 0) return;
                continue;
            }

            var period = (double)Stopwatch.Frequency / activeRate;
            var next = (double)Stopwatch.GetTimestamp();
            while (activeRate == Volatile.Read(ref rate) && !stopping.WaitOne(0))
            {
                next += period;
                var remaining = next - Stopwatch.GetTimestamp();
                if (remaining <= 0)
                {
                    next = Stopwatch.GetTimestamp();
                }
                else
                {
                    var due = -(long)Math.Ceiling(remaining / Stopwatch.Frequency * 10_000_000);
                    var wake = !handle.IsInvalid && SetWaitableTimer(handle, in due, 0, 0, 0, false)
                        ? WaitHandle.WaitAny(timedSignals)
                        : WaitHandle.WaitAny(signals, (int)Math.Ceiling(-due / 10_000.0));
                    if (wake == 0) return;
                    if (wake == 1) break;
                }

                if (Interlocked.Exchange(ref queued, 1) != 0) continue;
                try
                {
                    dispatcher.BeginInvoke((Action)(() =>
                    {
                        try { if (Volatile.Read(ref rate) != 0) paint(); }
                        finally { Volatile.Write(ref queued, 0); }
                    }));
                }
                catch (InvalidOperationException)
                {
                    return;
                }
            }
        }
    }

    public void Dispose()
    {
        Interlocked.Exchange(ref rate, 0);
        stopping.Set();
        thread.Join();
        configurationChanged.Dispose();
        stopping.Dispose();
    }

    [DllImport("kernel32.dll", EntryPoint = "CreateWaitableTimerExW", CharSet = CharSet.Unicode)]
    private static extern SafeWaitHandle CreateWaitableTimerEx(nint attributes, string? name, uint flags, uint access);
    [DllImport("kernel32.dll")]
    private static extern bool SetWaitableTimer(SafeWaitHandle timer, in long dueTime, int period,
                                                nint callback, nint value, bool wake);
}

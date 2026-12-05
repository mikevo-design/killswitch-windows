using System;

namespace KillSwitch
{
    // Discrete frame choices are independent of UI timer cadence and service latency.
    class MascotMotion
    {
        public enum Phase { Idle, Anticipation, Waiting, Success }
        public Phase State { get; private set; }
        public bool Enabling { get; private set; }
        public int Frame { get; private set; }

        public void Begin(bool enabling, bool animate)
        {
            Reset(); Enabling = enabling;
            if (animate) State = Phase.Anticipation;
        }
        public void Complete(bool success, bool animate)
        {
            if (!success || !animate || State == Phase.Idle) { Reset(); return; }
            State = Phase.Success;
            Frame = Enabling ? 2 : 4;
        }
        public bool Advance(long elapsed)
        {
            int before = Frame;
            if (State == Phase.Anticipation)
            {
                Frame = Enabling ? 1 : 2;
                if (elapsed >= 80) State = Phase.Waiting;
            }
            else if (State == Phase.Success)
            {
                // 270 ms of result motion; the final pose is never shown before success.
                if (elapsed >= 270) Reset();
                else if (Enabling) Frame = elapsed < 80 ? 2 : elapsed < 180 ? 3 : 1;
                else Frame = elapsed < 90 ? 4 : elapsed < 180 ? 1 : 4;
            }
            return before != Frame;
        }
        public void Reset() { State = Phase.Idle; Frame = 0; }
    }
}

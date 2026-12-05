using System;
using KillSwitch;
class MascotTests
{
    static int checks;
    static void Check(bool value, string name) { if (!value) throw new Exception(name); checks++; }
    static void Main()
    {
        MascotMotion motion = new MascotMotion();
        Check(motion.Frame == 0 && motion.State == MascotMotion.Phase.Idle, "Idle does not animate");
        motion.Begin(true,true); motion.Advance(0); Check(motion.Frame == 1, "Enable anticipation");
        motion.Advance(80); motion.Advance(10000); Check(motion.Frame == 1 && motion.State == MascotMotion.Phase.Waiting,"Long request holds anticipation, no premature success");
        motion.Complete(false,true); Check(motion.Frame == 0 && motion.State == MascotMotion.Phase.Idle,"Failure resets immediately");
        motion.Begin(true,true); motion.Advance(80); motion.Complete(true,true);
        motion.Advance(0); Check(motion.Frame == 2,"Successful enable starts bite");
        motion.Advance(100); Check(motion.Frame == 3,"Only successful enable severs cable");
        motion.Advance(270); Check(motion.Frame == 0 && motion.State == MascotMotion.Phase.Idle,"Enable animation stops at original");
        motion.Begin(false,true); motion.Advance(80); Check(motion.Frame == 2,"Disable anticipation");
        motion.Complete(true,true); motion.Advance(0); Check(motion.Frame == 4,"Disable releases cable");
        motion.Advance(270); Check(motion.Frame == 0,"Disable returns to original");
        motion.Begin(true,false); motion.Advance(100); motion.Complete(true,false); Check(motion.Frame == 0 && motion.State == MascotMotion.Phase.Idle,"Reduced motion is static");
        motion.Begin(true,true); motion.Complete(true,true); motion.Begin(false,true); motion.Advance(0); Check(motion.Frame == 2 && !motion.Enabling,"New action replaces old sequence");
        motion.Complete(false,true); motion.Complete(true,true); Check(motion.Frame == 0,"Stale success cannot restart a cancelled sequence");
        Console.WriteLine("PASS: " + checks + " mascot state, timing, failure, interruption and reduced-motion checks.");
    }
}

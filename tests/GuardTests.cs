using System;
using System.IO;
using KillSwitch;
class GuardTests
{
    static int checks;
    static void Check(bool value, string name) { if (!value) throw new Exception(name); checks++; }
    static void Main()
    {
        string dir = Path.Combine(Environment.CurrentDirectory, "output", "guard-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        string trusted = Guid.NewGuid().ToString();
        int mutations = 0; string lastGuid = ""; bool degraded = false, enabled = false, missing = false, failure = false;
        Func<string,string,string,RunResult> fake = delegate(string action, string ip, string guid)
        {
            lastGuid = guid;
            if (action != "Status") mutations++;
            if (action == "On" && failure) return new RunResult { Error = "KS:firewallError", HasState = true, Degraded = true };
            if (action == "On") { enabled = true; degraded = false; }
            if (action == "Off") { enabled = false; degraded = false; }
            return new RunResult { Ok = true, HasState = true, On = enabled && !degraded, Degraded = degraded,
                VpnState = missing ? "MISSING" : "UP", SelectedGuid = guid, Ip = ip };
        };
        using (GuardService guard = new GuardService(dir, fake))
        {
            guard.Reconcile(); Check(mutations == 0, "Fresh service must not change firewall");
            Check(!guard.Execute("On", "1.2.3.4", "").Ok, "Explicit GUID required");
            missing = true; Check(!guard.Execute("On", "1.2.3.4", trusted).Ok, "Missing selected adapter rejected"); missing = false;
            Check(guard.Execute("On", "1.2.3.4", trusted).Ok, "Enable succeeds");
            Check(File.ReadAllText(Path.Combine(dir,"trusted-guid.txt")) == trusted, "GUID persisted");
            Check(File.ReadAllText(Path.Combine(dir,"enabled.txt")) == "true", "Intent persisted");
            int before=mutations; guard.Reconcile(); Check(mutations == before, "Healthy rules not rewritten on each poll");
            degraded=true; guard.Reconcile(); Check(mutations == before+1 && lastGuid == trusted, "New adapter coverage repaired with selected GUID");
            missing=true; degraded=true; guard.Reconcile(); Check(lastGuid == trusted, "Missing GUID never replaced by a name heuristic"); missing=false;
            degraded=true; failure=true; guard.Reconcile();
            Check(!string.IsNullOrEmpty(guard.Execute("Status",null,null).MonitorError), "Repair failure reported"); failure=false;
            guard.Reconcile(); Check(guard.Execute("Status",null,null).MonitorError == "", "Successful repair clears error");
            Check(guard.Execute("Off",null,null).Ok, "Recovery removes managed rules");
            before=mutations; guard.Reconcile(); Check(mutations == before, "Disabled intent prevents automatic re-enable");
        }
        File.WriteAllText(Path.Combine(dir,"enabled.txt"),"true"); degraded=true;
        using (GuardService restarted = new GuardService(dir,fake)) { restarted.Reconcile(); Check(lastGuid == trusted && enabled, "Restart restores persisted intent"); }
        RunResult original = new RunResult { Ok=true, HasState=true, On=true, SelectedGuid=trusted, Candidates="adapter\nname", ServiceAvailable=true, MonitorError="message" };
        RunResult decoded = ServiceBridge.Unpack(ServiceBridge.Pack(original));
        Check(decoded.SelectedGuid == trusted && decoded.Candidates == original.Candidates && decoded.ServiceAvailable, "IPC Unicode-safe round trip");
        using (MemoryStream wire = new MemoryStream())
        {
            new BinaryWriter(wire).Write(20000); wire.Position=0; bool rejected=false;
            try { ServiceBridge.Read(wire,8192); } catch(IOException) { rejected=true; }
            Check(rejected,"Oversized IPC request rejected before allocation");
        }
        string executable = Path.Combine(Environment.CurrentDirectory,"output","build","ArgsEcho.exe");
        string target = @"C:\Program Files\VPN-KillSwitch\KillSwitch.Service.exe";
        using (System.Diagnostics.Process process = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(executable,ServiceSetup.CreateArguments(target)) { UseShellExecute=false, RedirectStandardOutput=true, CreateNoWindow=true }))
        {
            string[] parsed = process.StandardOutput.ReadToEnd().Replace("\r","").Split('\n'); process.WaitForExit();
            Check(parsed[3] == "\""+target+"\"", "SCM receives a quoted binary path as one argument");
        }
        Console.WriteLine("PASS: " + checks + " service reconciliation, persistence and IPC checks; no real service or firewall changes.");
    }
}

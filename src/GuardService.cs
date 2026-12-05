using System;
using System.IO;
using System.IO.Pipes;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Threading;
using System.Net.NetworkInformation;

namespace KillSwitch
{
    class GuardService : ServiceBase
    {
        readonly object _gate = new object();
        readonly AutoResetEvent _wake = new AutoResetEvent(false);
        volatile bool _stopping;
        NamedPipeServerStream _listener;
        Thread _server, _monitor;
        RunResult _snapshot = new RunResult { Error = "KS:checkingAction", ServiceAvailable = true };
        string _monitorError = "";
        readonly string _dataDir;
        readonly Func<string, string, string, RunResult> _engine;
        string PathFor(string file) { return Path.Combine(_dataDir, file); }
        string Saved(string file) { return File.Exists(PathFor(file)) ? File.ReadAllText(PathFor(file)).Trim() : ""; }
        bool Desired { get { return Saved("enabled.txt") == "true"; } }
        string Trusted { get { return Saved("trusted-guid.txt"); } }

        public GuardService() : this(ServiceBridge.DataDir, Engine.Run) { }
        internal GuardService(string dataDir, Func<string, string, string, RunResult> engine)
        { _dataDir = dataDir; _engine = engine; ServiceName = ServiceBridge.Name; CanStop = true; CanShutdown = true; AutoLog = true; }
        protected override void OnStart(string[] args)
        {
            _server = new Thread(Listen); _server.IsBackground = true; _server.Start();
            _monitor = new Thread(Monitor); _monitor.IsBackground = true; _monitor.Start();
            NetworkChange.NetworkAddressChanged += NetworkChanged;
        }
        void NetworkChanged(object sender, EventArgs e) { _wake.Set(); }
        protected override void OnStop()
        {
            _stopping = true; NetworkChange.NetworkAddressChanged -= NetworkChanged; _wake.Set();
            if (_listener != null) _listener.Dispose();
            RequestAdditionalTime(140000);
            if (_server != null && !_server.Join(65000)) throw new System.TimeoutException("Command worker did not stop");
            if (_monitor != null && !_monitor.Join(65000)) throw new System.TimeoutException("Monitor did not stop");
            // Persistent firewall rules are deliberately retained when the service stops.
        }
        protected override void OnShutdown() { OnStop(); base.OnShutdown(); }
        void Save(string file, string text)
        {
            string path = PathFor(file), pending = path + ".pending";
            File.WriteAllText(pending, text);
            if (File.Exists(path)) File.Replace(pending, path, null); else File.Move(pending, path);
        }
        void Monitor()
        {
            while (!_stopping)
            {
                try
                {
                    Reconcile();
                }
                catch (Exception ex)
                {
                    _monitorError = ex.Message;
                    _snapshot = new RunResult { Error = ex.Message, MonitorError = ex.Message, ServiceAvailable = true };
                }
                _wake.WaitOne(3000);
            }
        }
        internal void Reconcile()
        {
            lock (_gate)
            {
                RunResult status = _engine("Status", null, Trusted);
                if (Desired && !string.IsNullOrEmpty(Trusted) && status.HasState && (!status.On || status.Degraded))
                {
                    status = _engine("On", null, Trusted);
                    _monitorError = status.Ok ? "" : status.Error;
                }
                else if (status.Ok && (!Desired || status.On)) _monitorError = "";
                status.ServiceAvailable = true; status.Automatic = Desired && !string.IsNullOrEmpty(Trusted); status.MonitorError = _monitorError; _snapshot = status;
            }
        }
        internal RunResult Execute(string action, string ip, string guid)
        {
            // Status reads a published snapshot and must not queue behind firewall work.
            if (action == "Status") return _snapshot;
            lock (_gate)
            {
                if (action != "On" && action != "Off") throw new InvalidOperationException("Invalid command");
                if (action == "On")
                {
                    Guid parsed;
                    if (!Guid.TryParse(guid, out parsed)) return new RunResult { Error = "KS:selectVpn", ServiceAvailable = true };
                    RunResult before = _engine("Status", null, guid);
                    if (!before.Ok || (before.VpnState != "UP" && before.VpnState != "DOWN")) return new RunResult { Error = before.Ok ? "KS:selectVpn" : before.Error, ServiceAvailable = true };
                }
                RunResult result = _engine(action, ip, action == "On" ? guid : Trusted);
                if (result.Ok)
                {
                    if (action == "On") Save("trusted-guid.txt", guid);
                    Save("enabled.txt", action == "On" ? "true" : "false");
                    _monitorError = "";
                }
                result.ServiceAvailable = true; result.Automatic = Desired && !string.IsNullOrEmpty(Trusted); result.MonitorError = _monitorError; _snapshot = result; _wake.Set();
                return result;
            }
        }
        void Listen()
        {
            while (!_stopping)
            {
                try
                {
                    PipeSecurity security = new PipeSecurity();
                    security.SetAccessRuleProtection(true, false);
                    security.AddAccessRule(new PipeAccessRule(new SecurityIdentifier(WellKnownSidType.NetworkSid, null), PipeAccessRights.FullControl, AccessControlType.Deny));
                    security.AddAccessRule(new PipeAccessRule(new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null), PipeAccessRights.FullControl, AccessControlType.Allow));
                    security.AddAccessRule(new PipeAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null), PipeAccessRights.FullControl, AccessControlType.Allow));
                    security.AddAccessRule(new PipeAccessRule(new SecurityIdentifier(Saved("owner-sid.txt")), PipeAccessRights.ReadWrite, AccessControlType.Allow));
                    using (NamedPipeServerStream pipe = new NamedPipeServerStream(ServiceBridge.Pipe, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous, 8192, 8192, security))
                    {
                        _listener = pipe; pipe.WaitForConnection();
                        // A client that never sends a request must not hold the pipe indefinitely.
                        using (System.Threading.Timer timeout = new System.Threading.Timer(delegate { try { pipe.Dispose(); } catch { } }, null, 70000, Timeout.Infinite))
                        {
                            string[] request = ServiceBridge.Read(pipe, 8192).Split('\n');
                            RunResult result;
                            try
                            {
                                if (request.Length != 3) throw new IOException("Invalid command");
                                result = Execute(request[0], request[1], request[2]);
                            }
                            catch (Exception ex) { result = new RunResult { Error = ex.Message, ServiceAvailable = true }; }
                            ServiceBridge.Write(pipe, ServiceBridge.Pack(result));
                        }
                    }
                }
                catch (Exception) { if (!_stopping) Thread.Sleep(250); }
            }
        }
        static void Main() { ServiceBase.Run(new GuardService()); }
    }
}

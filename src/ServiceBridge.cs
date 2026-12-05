using System;
using System.IO;
using System.IO.Pipes;
using System.Diagnostics;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace KillSwitch
{
    static class ServiceBridge
    {
        public const string Name = "VpnKillSwitchGuard";
        public const string Pipe = "VpnKillSwitchGuard.v1";
        public static readonly string InstallDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "VPN-KillSwitch");
        public static readonly string DataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "VPN-KillSwitch");

        public static void Write(Stream stream, string text)
        {
            byte[] data = Encoding.UTF8.GetBytes(text);
            if (data.Length > 1048576) throw new IOException("Message too large");
            BinaryWriter writer = new BinaryWriter(stream);
            writer.Write(data.Length); writer.Write(data); writer.Flush();
        }

        public static string Read(Stream stream, int maximum)
        {
            BinaryReader reader = new BinaryReader(stream);
            int size = reader.ReadInt32();
            if (size < 0 || size > maximum) throw new IOException("Invalid message length");
            byte[] data = reader.ReadBytes(size);
            if (data.Length != size) throw new EndOfStreamException();
            return Encoding.UTF8.GetString(data);
        }

        public static string Pack(RunResult result)
        {
            StringBuilder text = new StringBuilder();
            foreach (FieldInfo field in typeof(RunResult).GetFields(BindingFlags.Instance | BindingFlags.Public))
                text.Append(field.Name).Append('=').Append(Convert.ToBase64String(Encoding.UTF8.GetBytes(Convert.ToString(field.GetValue(result)) ?? ""))).Append('\n');
            return text.ToString();
        }

        public static RunResult Unpack(string text)
        {
            RunResult result = new RunResult();
            foreach (string line in text.Split('\n'))
            {
                int split = line.IndexOf('='); if (split < 1) continue;
                FieldInfo field = typeof(RunResult).GetField(line.Substring(0, split));
                if (field == null) continue;
                string value = Encoding.UTF8.GetString(Convert.FromBase64String(line.Substring(split + 1)));
                field.SetValue(result, field.FieldType == typeof(bool) ? (object)bool.Parse(value) : value);
            }
            return result;
        }

        public static RunResult Run(string action, string ip, string guid)
        {
            try
            {
                using (NamedPipeClientStream pipe = new NamedPipeClientStream(".", Pipe, PipeDirection.InOut, PipeOptions.Asynchronous))
                {
                    pipe.Connect(5000);
                    VerifyServer(pipe);
                    RunResult result = null; Exception error = null;
                    using (ManualResetEvent done = new ManualResetEvent(false))
                    {
                        Thread worker = new Thread(delegate()
                        {
                            try
                            {
                                Write(pipe, action + "\n" + (ip ?? "") + "\n" + (guid ?? ""));
                                result = Unpack(Read(pipe, 1048576));
                            }
                            catch (Exception ex) { error = ex; }
                            finally { done.Set(); }
                        });
                        worker.IsBackground = true; worker.Start();
                        if (!done.WaitOne(70000))
                        {
                            pipe.Dispose(); worker.Join();
                            return new RunResult { Error = "KS:timeout" };
                        }
                        worker.Join();
                    }
                    if (error != null) throw error;
                    return result;
                }
            }
            catch (Exception ex)
            {
                if (ex is IOException || ex is TimeoutException || ex is UnauthorizedAccessException || ex is InvalidOperationException)
                    return new RunResult { Error = "KS:serviceMissing" };
                return new RunResult { Error = ex.Message };
            }
        }

        static void VerifyServer(NamedPipeClientStream pipe)
        {
            uint pid;
            if (!GetNamedPipeServerProcessId(pipe.SafePipeHandle.DangerousGetHandle(), out pid)) throw new IOException("Cannot verify service");
            IntPtr manager = OpenSCManager(null, null, 1);
            if (manager == IntPtr.Zero) throw new IOException("Cannot query service manager");
            try
            {
                IntPtr service = OpenService(manager, Name, 0x0001 | 0x0004);
                if (service == IntPtr.Zero) throw new IOException("Cannot query installed service");
                try
                {
                    ServiceStatus status; int needed;
                    if (!QueryServiceStatusEx(service, 0, out status, Marshal.SizeOf(typeof(ServiceStatus)), out needed) || status.ProcessId != pid || status.State != 4)
                        throw new IOException("Unexpected pipe server");
                    QueryServiceConfig(service, IntPtr.Zero, 0, out needed);
                    if (needed < Marshal.SizeOf(typeof(ServiceConfig)) || needed > 65536) throw new IOException("Invalid service configuration");
                    IntPtr buffer = Marshal.AllocHGlobal(needed);
                    try
                    {
                        if (!QueryServiceConfig(service, buffer, needed, out needed)) throw new IOException("Cannot query service executable");
                        ServiceConfig config = (ServiceConfig)Marshal.PtrToStructure(buffer, typeof(ServiceConfig));
                        string path = Marshal.PtrToStringUni(config.BinaryPath).Trim();
                        string expected = Path.Combine(InstallDir, "KillSwitch.Service.exe");
                        if (!string.Equals(path, "\"" + expected + "\"", StringComparison.OrdinalIgnoreCase) && !string.Equals(path, expected, StringComparison.OrdinalIgnoreCase))
                            throw new IOException("Unexpected service executable");
                    }
                    finally { Marshal.FreeHGlobal(buffer); }
                }
                finally { CloseServiceHandle(service); }
            }
            finally { CloseServiceHandle(manager); }
        }

        [StructLayout(LayoutKind.Sequential)] struct ServiceStatus
        { public uint Type, State, Controls, Win32Exit, SpecificExit, CheckPoint, WaitHint, ProcessId, Flags; }
        [StructLayout(LayoutKind.Sequential)] struct ServiceConfig
        { public uint Type, StartType, ErrorControl; public IntPtr BinaryPath, LoadGroup; public uint Tag; public IntPtr Dependencies, Account, DisplayName; }
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr OpenSCManager(string machine, string database, uint access);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr OpenService(IntPtr manager, string name, uint access);
        [DllImport("advapi32.dll", SetLastError = true)] static extern bool QueryServiceStatusEx(IntPtr service, int level, out ServiceStatus status, int size, out int needed);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool QueryServiceConfig(IntPtr service, IntPtr buffer, int size, out int needed);
        [DllImport("advapi32.dll")] static extern bool CloseServiceHandle(IntPtr handle);

        [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetNamedPipeServerProcessId(IntPtr pipe, out uint pid);
    }
}

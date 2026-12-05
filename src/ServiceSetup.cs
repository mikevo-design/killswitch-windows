using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;

namespace KillSwitch
{
    static class ServiceSetup
    {
        static void SecureDirectory(string path)
        {
            Directory.CreateDirectory(path);
            if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) throw new IOException("Reparse point is not allowed");
            DirectorySecurity security = new DirectorySecurity();
            security.SetAccessRuleProtection(true, false);
            security.SetOwner(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null));
            InheritanceFlags inherit = InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit;
            foreach (WellKnownSidType sid in new WellKnownSidType[] { WellKnownSidType.LocalSystemSid, WellKnownSidType.BuiltinAdministratorsSid })
                security.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(sid, null), FileSystemRights.FullControl, inherit, PropagationFlags.None, AccessControlType.Allow));
            security.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid, null), FileSystemRights.ReadAndExecute, inherit, PropagationFlags.None, AccessControlType.Allow));
            Directory.SetAccessControl(path, security);
            foreach (string file in Directory.GetFiles(path))
            {
                if ((File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0) throw new IOException("Reparse point is not allowed");
                FileSecurity permissions = new FileSecurity();
                permissions.SetAccessRuleProtection(true, false);
                permissions.SetOwner(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null));
                foreach (WellKnownSidType sid in new WellKnownSidType[] { WellKnownSidType.LocalSystemSid, WellKnownSidType.BuiltinAdministratorsSid })
                    permissions.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(sid, null), FileSystemRights.FullControl, AccessControlType.Allow));
                permissions.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid, null), FileSystemRights.ReadAndExecute, AccessControlType.Allow));
                File.SetAccessControl(file, permissions);
            }
        }
        static void Sc(string arguments)
        {
            using (Process process = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "sc.exe"), arguments) { UseShellExecute = false, CreateNoWindow = true }))
            { process.WaitForExit(); if (process.ExitCode != 0) throw new InvalidOperationException("Service configuration failed: " + process.ExitCode); }
        }
        static bool Exists()
        {
            using (ServiceController service = new ServiceController(ServiceBridge.Name))
            { try { ServiceControllerStatus status = service.Status; return true; } catch (InvalidOperationException) { return false; } }
        }
        static void Stop()
        {
            using (ServiceController service = new ServiceController(ServiceBridge.Name))
            {
                if (service.Status != ServiceControllerStatus.Stopped)
                { service.Stop(); service.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(150)); }
            }
        }
        public static void Install(string ownerSid)
        {
            if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator)) throw new UnauthorizedAccessException();
            SecurityIdentifier owner = new SecurityIdentifier(ownerSid);
            string source = Path.Combine(Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location), "KillSwitch.Service.exe");
            if (!File.Exists(source)) throw new FileNotFoundException("KS:installFailed");
            bool exists = Exists(); if (exists) Stop();
            SecureDirectory(ServiceBridge.InstallDir); SecureDirectory(ServiceBridge.DataDir);
            string target = Path.Combine(ServiceBridge.InstallDir, "KillSwitch.Service.exe");
            if (File.Exists(target) && (File.GetAttributes(target) & FileAttributes.ReparsePoint) != 0) throw new IOException("Reparse point is not allowed");
            File.Copy(source, target, true);
            SecureDirectory(ServiceBridge.InstallDir);
            File.WriteAllText(Path.Combine(ServiceBridge.DataDir, "owner-sid.txt"), owner.Value);
            if (!exists) Sc(CreateArguments(target));
            Sc("failure " + ServiceBridge.Name + " reset= 86400 actions= restart/5000/restart/10000/restart/30000");
            using (ServiceController service = new ServiceController(ServiceBridge.Name))
            { service.Start(); service.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(30)); }
        }
        internal static string CreateArguments(string target)
        { return "create " + ServiceBridge.Name + " binPath= \"\\\"" + target + "\\\"\" start= auto obj= LocalSystem DisplayName= \"Kill Switch Guard\""; }
        public static void Remove()
        {
            if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator)) throw new UnauthorizedAccessException();
            if (Exists()) Stop();
            SecureDirectory(ServiceBridge.DataDir);
            RunResult result = Engine.Run("Off", null);
            if (!result.Ok) throw new InvalidOperationException(result.Error);
            File.WriteAllText(Path.Combine(ServiceBridge.DataDir, "enabled.txt"), "false");
            if (Exists()) Sc("delete " + ServiceBridge.Name);
        }
        public static void LaunchInstall()
        {
            ProcessStartInfo start = new ProcessStartInfo(Assembly.GetExecutingAssembly().Location,
                "--install-service " + WindowsIdentity.GetCurrent().User.Value);
            start.UseShellExecute = true; start.Verb = "runas";
            using (Process process = Process.Start(start))
            { process.WaitForExit(); if (process.ExitCode != 0) throw new InvalidOperationException("KS:installFailed"); }
        }
    }
}

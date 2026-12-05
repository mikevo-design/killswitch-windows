using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;

namespace KillSwitch
{
    static class Diagnostics
    {
        public static string Tcp(string address)
        {
            IPAddress ip = IPAddress.Parse(address);
            using (TcpClient client = new TcpClient(ip.AddressFamily))
            {
                try { return client.ConnectAsync(ip, 443).Wait(4000) && client.Connected ? "reachable" : "timeout"; }
                catch (Exception ex) { return "unavailable (" + ex.GetType().Name + ")"; }
            }
        }
        public static string Dns()
        {
            using (UdpClient client = new UdpClient())
            {
                try
                {
                    client.Client.ReceiveTimeout = 3000;
                    client.Connect("1.1.1.1", 53);
                    byte[] id = Guid.NewGuid().ToByteArray();
                    using (MemoryStream packet = new MemoryStream())
                    {
                        byte[] header = { id[0], id[1], 1, 0, 0, 1, 0, 0, 0, 0, 0, 0 }; packet.Write(header, 0, header.Length);
                        foreach (string label in new string[] { "ks-" + Guid.NewGuid().ToString("N"), "example", "com" })
                        { byte[] bytes = Encoding.ASCII.GetBytes(label); packet.WriteByte((byte)bytes.Length); packet.Write(bytes, 0, bytes.Length); }
                        byte[] end = { 0, 0, 1, 0, 1 }; packet.Write(end, 0, end.Length);
                        byte[] data = packet.ToArray(); client.Send(data, data.Length);
                        IPEndPoint remote = new IPEndPoint(IPAddress.Any, 0); byte[] response = client.Receive(ref remote);
                        return response.Length >= 12 && response[0] == id[0] && response[1] == id[1] && (response[2] & 0x80) != 0 ? "response received" : "invalid response";
                    }
                }
                catch (Exception ex) { return "unavailable (" + ex.GetType().Name + ")"; }
            }
        }
        public static string Save(RunResult status, out bool reachable)
        {
            string ipv4 = Tcp("1.1.1.1"), ipv6 = Tcp("2606:4700:4700::1111"), dns = Dns();
            reachable = ipv4 == "reachable" || ipv6 == "reachable";
            string summary = L.T("reportTitle") + "\r\n" +
                L.T("reportProtection", L.T(!status.HasState ? "unknown" : status.On ? "on" : status.Degraded ? "incomplete" : "off")) + "\r\n" +
                L.T(status.ServiceAvailable ? "serviceRunning" : "serviceMissing") + "\r\n" + L.T(status.Automatic ? "autoControlOn" : "autoControlOff") + "\r\n" +
                L.T(status.VpnState == "UP" ? "vpnUp" : status.VpnState == "MISSING" ? "vpnMissing" : status.VpnState == "DOWN" ? "vpnDown" : "vpnUnselected") + "\r\n" +
                L.T("reportProbe", "IPv4 TCP", L.T(ipv4 == "reachable" ? "probeReached" : "probeUnavailable")) + "\r\n" +
                L.T("reportProbe", "IPv6 TCP", L.T(ipv6 == "reachable" ? "probeReached" : "probeUnavailable")) + "\r\n" +
                L.T("reportProbe", L.T("reportDns"), L.T(dns == "response received" ? "probeReached" : "probeUnavailable")) + "\r\n\r\n" + L.T("diagnosticCaveat") + "\r\n\r\n";
            string text = summary + "Technical details / " + DateTime.UtcNow.ToString("o") + "\r\n" +
                "Service: " + status.ServiceAvailable + "\r\nProtection: " + (status.HasState ? status.On ? "ON" : status.Degraded ? "INCOMPLETE" : "OFF" : "UNKNOWN") +
                "\r\nSelected adapter GUID: " + status.SelectedGuid + "\r\nVPN adapter: " + status.VpnState +
                "\r\nOther adapters: " + status.Adapters + "\r\nError: " + status.Error + "\r\nMonitor: " + status.MonitorError +
                "\r\nIPv4 TCP 443 (1.1.1.1): " + ipv4 + "\r\nIPv6 TCP 443 (2606:4700:4700::1111): " + ipv6 +
                "\r\nDNS UDP 53 (1.1.1.1): " + dns +
                "\r\n\r\n" + L.T("diagnosticCaveat") +
                "\r\nThis is a reachability check using the current route. It is not a leak test. No adapter, VPN connection, route or firewall rule was changed.\r\n" +
                "IPv6 leak blocking has NOT been tested on a working IPv6 connection.\r\n";
            string directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VPN-KillSwitch", "reports");
            Directory.CreateDirectory(directory);
            string path = Path.Combine(directory, "diagnostics-" + DateTime.UtcNow.ToString("yyyyMMdd-HHmmss-fff") + ".txt");
            File.WriteAllText(path, text, new UTF8Encoding(true)); return path;
        }
    }
}

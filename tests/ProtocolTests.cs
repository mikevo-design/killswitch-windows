using System;
using System.Reflection;
using KillSwitch;
class ProtocolTests
{
    static void Check(bool condition, string message) { if (!condition) throw new Exception(message); }
    static void Main()
    {
        RunResult result = Engine.Run("On", "203.0.113.42,203.0.113.43");
        Check(result.Ok && result.On && result.HasState, "PowerShell IPC result");
        Check(result.Ip == "203.0.113.42,203.0.113.43", "IP argument round trip; received: [" + result.Ip + "]; fixture: " + result.Adapters);
        System.Text.Encoding inputEncoding = Console.InputEncoding;
        try
        {
            Console.InputEncoding = new System.Text.UTF8Encoding(true);
            RunResult utf8Input = Engine.Run("On", "203.0.113.42,203.0.113.43");
            Check(utf8Input.Ok && utf8Input.Ip == "203.0.113.42,203.0.113.43", "UTF-8 stdin preamble preserves parameter binding");
        }
        finally { Console.InputEncoding = inputEncoding; }
        Check(result.Tunnel == "Тестовый VPN", "UTF-8 round trip");
        result = Engine.Run("Off", null);
        Check(!result.Ok && result.Error.StartsWith("Проверка ошибки"), "Error and exit code round trip");
        MethodInfo parse = typeof(Engine).GetMethod("Parse", BindingFlags.NonPublic | BindingFlags.Static);
        result = (RunResult)parse.Invoke(null, new object[] { "STATE=BOGUS", "", 0 });
        Check(!result.Ok && !result.HasState, "Unknown status rejected");
        result = (RunResult)parse.Invoke(null, new object[] { "", "", 0 });
        Check(!result.Ok && !result.HasState, "Empty result rejected");
        result = (RunResult)parse.Invoke(null, new object[] { "STATE=DEGRADED", "", 0 });
        Check(result.Degraded && !result.On && result.HasState, "Degraded state parsed");
        bool rejected = false;
        try { Engine.Run("On", "1.2.3.4'; exit"); } catch (ArgumentException) { rejected = true; }
        Check(rejected, "Non-IP command argument rejected");
        Check(L.Resolve("auto", new System.Globalization.CultureInfo("es-MX")) == "es", "Spanish parent culture");
        Check(L.Resolve("auto", new System.Globalization.CultureInfo("zh-CN")) == "zh", "Chinese parent culture");
        Check(L.Resolve("auto", new System.Globalization.CultureInfo("de-DE")) == "en", "Unsupported language fallback");
        Check(L.Resolve("ru", new System.Globalization.CultureInfo("en-US")) == "ru", "Explicit preference wins");
        foreach (string language in new string[] { "en", "ru", "es", "zh" })
        {
            L.Select(language, false);
            Check(L.T("on") != "on", "Embedded locale loaded: " + language);
            Check(!L.Error("KS:invalidIp:bad-address").Contains("{0}"), "Error parameter formatted: " + language);
            Check(L.Error("KS:invalidIp:bad-address").Contains("bad-address"), "Error parameter preserved: " + language);
            Check(L.T("help").Length > 100, "Help translated: " + language);
        }
        Console.WriteLine("PASS: 29 protocol and localization checks with inert embedded script.");
    }
}

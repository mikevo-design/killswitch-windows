using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Xml;

namespace KillSwitch
{
    static class L
    {
        public static readonly string[] SupportedCodes = FindLanguages();
        static Dictionary<string, string> _english = Read("en");
        static Dictionary<string, string> _strings = _english;
        public static string Preference = "auto";
        public static string Language = "en";
        static readonly CultureInfo SystemLanguage = CultureInfo.CurrentUICulture;
        static readonly string SettingsPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VPN-KillSwitch", "language.txt");

        public static string Resolve(string preference, CultureInfo systemLanguage)
        {
            if (preference != "auto") return Array.IndexOf(SupportedCodes, preference) >= 0 ? preference : "en";
            for (CultureInfo culture = systemLanguage; !string.IsNullOrEmpty(culture.Name); culture = culture.Parent)
                if (Array.IndexOf(SupportedCodes, culture.Name) >= 0) return culture.Name;
            return "en";
        }

        static string[] FindLanguages()
        {
            List<string> codes = new List<string>();
            foreach (string resource in Assembly.GetExecutingAssembly().GetManifestResourceNames())
                if (resource.StartsWith("KillSwitch.Locale.", StringComparison.Ordinal)) codes.Add(resource.Substring("KillSwitch.Locale.".Length));
            codes.Sort(StringComparer.Ordinal);
            return codes.ToArray();
        }

        public static string NativeName(string code)
        {
            try { return CultureInfo.GetCultureInfo(code).NativeName; }
            catch (CultureNotFoundException) { return code; }
        }

        public static void Initialize()
        {
            Select("auto", false);
        }

        public static void Select(string preference, bool save)
        {
            if (Array.IndexOf(SupportedCodes, preference) < 0) preference = "auto";
            Preference = preference;
            Language = Resolve(preference, SystemLanguage);
            _strings = Language == "en" ? _english : Read(Language);
            if (save)
            {
                // An unwritable preference must not prevent changing the current UI.
                try { Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)); File.WriteAllText(SettingsPath, preference); }
                catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
        }

        static Dictionary<string, string> Read(string language)
        {
            Dictionary<string, string> result = new Dictionary<string, string>(StringComparer.Ordinal);
            using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("KillSwitch.Locale." + language))
            {
                if (stream == null) return result;
                XmlReaderSettings settings = new XmlReaderSettings();
                settings.DtdProcessing = DtdProcessing.Prohibit;
                using (XmlReader reader = XmlReader.Create(stream, settings))
                    while (reader.Read())
                        if (reader.NodeType == XmlNodeType.Element && reader.Name == "s")
                        {
                            string key = reader.GetAttribute("key");
                            using (XmlReader entry = reader.ReadSubtree())
                            { entry.Read(); result.Add(key, entry.ReadElementContentAsString()); }
                        }
            }
            return result;
        }

        public static string T(string key, params object[] args)
        {
            string value;
            if (!_strings.TryGetValue(key, out value) && !_english.TryGetValue(key, out value)) value = key;
            return args.Length == 0 ? value : string.Format(CultureInfo.CurrentCulture, value, args);
        }

        public static string Error(string error)
        {
            if (string.IsNullOrEmpty(error)) return "";
            if (error.StartsWith("KS:", StringComparison.Ordinal))
            {
                string[] parts = error.Substring(3).Split(new char[] { ':' }, 2);
                return T(parts[0], parts.Length > 1 ? parts[1] : "");
            }
            return T("systemError") + "\n" + error;
        }
    }
}

using System;
using System.Reflection;
using System.Windows.Forms;
using KillSwitch;
class LocaleUiTests
{
    static T Field<T>(MainForm form, string name) { return (T)typeof(MainForm).GetField(name, BindingFlags.NonPublic | BindingFlags.Instance).GetValue(form); }
    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        L.Select("en", false);
        using (MainForm form = new MainForm("on"))
        {
            form.Show(); Application.DoEvents();
            if (Field<Label>(form,"_title").Bounds.IntersectsWith(Field<ActionButton>(form,"_help").Bounds)) throw new Exception("Title background overlaps help button");
            if (Field<ActionButton>(form,"_language").Visible || Field<ActionButton>(form,"_refresh").Visible || Field<ActionButton>(form,"_diagnose").Visible) throw new Exception("Removed controls must stay hidden");
            MethodInfo showHelp=typeof(MainForm).GetMethod("ShowHelp",BindingFlags.NonPublic|BindingFlags.Instance);
            HelpPanel help=Field<HelpPanel>(form,"_helpPanel");
            showHelp.Invoke(form,null); if(!help.Visible) throw new Exception("Custom help did not open");
            showHelp.Invoke(form,null); if(help.Visible) throw new Exception("Repeated help click did not close panel");
            showHelp.Invoke(form,null);
            ActionButton close=(ActionButton)typeof(HelpPanel).GetField("_close",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(help);
            close.PerformClick(); if(help.Visible) throw new Exception("Custom close button did not close help");
            ActionButton selector = Field<ActionButton>(form, "_language");
            ContextMenuStrip menu = Field<ContextMenuStrip>(form, "_languageMenu");
            foreach (string language in L.SupportedCodes)
            {
                menu.Items[Array.IndexOf(L.SupportedCodes, language) + 1].PerformClick();
                Application.DoEvents();
                if (L.Language != language || !selector.Text.StartsWith(L.NativeName(language))) throw new Exception("Language selector lost its selection: " + language);
                if (Field<Label>(form, "_state").Text != L.T("on")) throw new Exception("Status not translated: " + language);
                if (Field<Label>(form, "_server").Bottom > Field<IpBox>(form, "_ip").Top) throw new Exception("Field label overlaps input: " + language);
                if (Field<ActionButton>(form, "_button").Loading) throw new Exception("Language change triggered loading");
            }
            menu.Items[0].PerformClick(); Application.DoEvents();
            if (L.Preference != "auto") throw new Exception("Auto selection not restored");
            form.Close();
        }
        Console.WriteLine("PASS: runtime language switching, Auto selection and field layout for all embedded locales; no firewall changes.");
    }
}

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace KillSwitch
{
    static class Palette
    {
        public static readonly Color Bg = Color.FromArgb(9, 12, 9);
        public static readonly Color Text = Color.FromArgb(245, 245, 245);
        public static readonly Color Muted = Color.FromArgb(157, 172, 151);
        public static readonly Color Amber = Color.FromArgb(181, 255, 0);
        public static readonly Color Field = Color.FromArgb(19, 25, 17);
        public static readonly Color Line = Color.FromArgb(49, 65, 39);
        public static readonly Color Error = Color.FromArgb(225, 98, 104);
        public static readonly Color Ink = Color.FromArgb(13, 20, 4);
    }

    class RunResult
    {
        public bool Ok;
        public bool HasState;
        public bool On;
        public bool Degraded;
        public string Error;
        public string Ip;
        public string Tunnel;
        public string Adapters;
        public string Candidates;
        public string SelectedGuid;
        public string VpnState;
        public bool ServiceAvailable;
        public bool Automatic;
        public string MonitorError = "";
    }

    static class Engine
    {
        public static RunResult Run(string action, string serverIp, string trustedGuid = "")
        {
            if (action != "Status" && action != "On" && action != "Off") throw new ArgumentException("Unknown action");
            if (!System.Text.RegularExpressions.Regex.IsMatch(serverIp ?? "", @"^[0-9.,;\s]*$"))
                throw new ArgumentException("KS:needIp");
            Guid id;
            if (!string.IsNullOrEmpty(trustedGuid) && !Guid.TryParse(trustedGuid, out id)) throw new ArgumentException("KS:selectVpn");
            return RunCore(action, serverIp, trustedGuid);
        }

        static RunResult RunCore(string action, string serverIp, string trustedGuid)
        {
            string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            StringBuilder args = new StringBuilder();
            // Framework StreamWriter can prefix redirected stdin with a UTF-8 BOM
            // when the parent console uses UTF-8. A BOM inside a string prevents
            // Windows PowerShell from recognizing the leading param block.
            args.Append("$m=New-Object IO.MemoryStream; [Console]::OpenStandardInput().CopyTo($m); $s=[Text.Encoding]::UTF8.GetString($m.ToArray()).TrimStart([char]0xFEFF); & ([scriptblock]::Create($s)) -Action ");
            args.Append(action);
            if (!string.IsNullOrEmpty(trustedGuid)) args.Append(" -TrustedGuid '" + trustedGuid + "'");
            if (!string.IsNullOrEmpty(serverIp))
            {
                args.Append(" -ServerIp ");
                args.Append("'" + serverIp + "'");
            }

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = ps;
            psi.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand " +
                Convert.ToBase64String(Encoding.Unicode.GetBytes(args.ToString()));
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.RedirectStandardInput = true;

            Process process = new Process();
            process.StartInfo = psi;
            process.Start();
            byte[] outBytes = new byte[0];
            byte[] errBytes = new byte[0];
            Thread outThread = new Thread(delegate()
            {
                using (MemoryStream ms = new MemoryStream())
                {
                    process.StandardOutput.BaseStream.CopyTo(ms);
                    outBytes = ms.ToArray();
                }
            });
            Thread errThread = new Thread(delegate()
            {
                using (MemoryStream ms = new MemoryStream())
                {
                    process.StandardError.BaseStream.CopyTo(ms);
                    errBytes = ms.ToArray();
                }
            });
            outThread.Start();
            errThread.Start();
            byte[] scriptBytes = Encoding.UTF8.GetBytes(ReadScript());
            process.StandardInput.BaseStream.Write(scriptBytes, 0, scriptBytes.Length);
            process.StandardInput.Close();
            if (!process.WaitForExit(60000))
            {
                try { process.Kill(); } catch { }
                process.WaitForExit();
                outThread.Join();
                errThread.Join();
                process.Dispose();
                RunResult timeout = new RunResult();
                timeout.Error = "KS:timeout";
                return timeout;
            }
            outThread.Join();
            errThread.Join();

            RunResult parsed = Parse(Decode(outBytes), Decode(errBytes), process.ExitCode);
            process.Dispose();
            return parsed;
        }

        static string Decode(byte[] data)
        {
            if (data == null || data.Length == 0) return "";
            if (data.Length >= 2 && data[0] == 0xFF && data[1] == 0xFE)
                return Encoding.Unicode.GetString(data);
            if (data.Length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF)
                return Encoding.UTF8.GetString(data);
            int zeros = 0;
            int sample = Math.Min(data.Length, 80);
            for (int i = 1; i < sample; i += 2) if (data[i] == 0) zeros++;
            if (zeros > 8) return Encoding.Unicode.GetString(data);
            return Encoding.UTF8.GetString(data);
        }

        static string ReadScript()
        {
            Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("KillSwitch.Script");
            if (stream == null) throw new InvalidOperationException("KS:damaged");
            using (stream)
            using (StreamReader reader = new StreamReader(stream, Encoding.UTF8, true))
            {
                return reader.ReadToEnd();
            }
        }

        static RunResult Parse(string stdout, string stderr, int exitCode)
        {
            RunResult result = new RunResult();
            Dictionary<string, string> map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            string[] lines = (stdout ?? "").Replace("\0", "").Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            foreach (string rawLine in lines)
            {
                string line = rawLine.Trim().TrimStart('\uFEFF');
                int eq = line.IndexOf('=');
                if (eq <= 0) continue;
                map[line.Substring(0, eq).Trim()] = line.Substring(eq + 1).Trim();
            }

            string state;
            if (map.TryGetValue("STATE", out state))
            {
                result.HasState = state == "ON" || state == "OFF" || state == "DEGRADED";
                result.On = string.Equals(state, "ON", StringComparison.OrdinalIgnoreCase);
                result.Degraded = string.Equals(state, "DEGRADED", StringComparison.OrdinalIgnoreCase);
            }
            string ip;
            if (map.TryGetValue("IP", out ip)) result.Ip = ip;
            string tunnel;
            if (map.TryGetValue("TUNNEL", out tunnel)) result.Tunnel = tunnel;
            string adapters;
            if (map.TryGetValue("ADAPTERS", out adapters)) result.Adapters = adapters;
            map.TryGetValue("CANDIDATES", out result.Candidates);
            map.TryGetValue("TRUSTEDGUID", out result.SelectedGuid);
            map.TryGetValue("VPNSTATE", out result.VpnState);

            string error;
            map.TryGetValue("ERROR", out error);
            if (string.IsNullOrEmpty(error) && exitCode != 0)
            {
                error = (stderr ?? "").Replace("\0", "").Trim();
                if (error.IndexOf("<Objs", StringComparison.Ordinal) >= 0) error = "";
                if (string.IsNullOrEmpty(error)) error = "KS:firewallError";
            }
            result.Error = error ?? "";
            result.Ok = exitCode == 0 && result.HasState && string.IsNullOrEmpty(result.Error);
            return result;
        }
    }

    class Lamp : Control
    {
        Color _color = Color.FromArgb(120, 120, 120);

        public Lamp()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            TabStop = false;
            BackColor = Palette.Bg;
            Size = new Size(16, 16);
        }

        public void SetColor(Color color)
        {
            _color = color;
            Invalidate();
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.None;
            using (SolidBrush bg = new SolidBrush(Palette.Bg))
                e.Graphics.FillRectangle(bg, ClientRectangle);
            using (SolidBrush glow = new SolidBrush(Color.FromArgb(48, _color)))
                e.Graphics.FillRectangle(glow, 0, 0, Width - 1, Height - 1);
            using (SolidBrush core = new SolidBrush(_color))
                e.Graphics.FillRectangle(core, 4, 4, Width - 9, Height - 9);
        }
    }

    class IpBox : Panel
    {
        public readonly TextBox Edit;
        bool _hot;

        public IpBox()
        {
            BackColor = Palette.Field;
            Padding = new Padding(14, 12, 14, 12);
            Height = 48;
            Edit = new TextBox();
            Edit.BorderStyle = BorderStyle.None;
            Edit.Dock = DockStyle.Fill;
            Edit.BackColor = Palette.Field;
            Edit.ForeColor = Palette.Text;
            Edit.Font = new Font("Consolas", 12f);
            Edit.AccessibleName = L.T("ipAccessible");
            Edit.GotFocus += delegate { Invalidate(); };
            Edit.LostFocus += delegate { Invalidate(); };
            Controls.Add(Edit);
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            _hot = true;
            Invalidate();
            base.OnMouseEnter(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            _hot = false;
            Invalidate();
            base.OnMouseLeave(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            Color border = Edit.Focused ? Palette.Amber : (_hot ? Color.FromArgb(80, 80, 80) : Palette.Line);
            using (Pen pen = new Pen(border))
                e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        }
    }

    class ActionButton : Control
    {
        bool _hot;
        bool _down;
        bool _primary;
        bool _danger;
        bool _loading;
        readonly System.Windows.Forms.Timer _loadingTimer;
        readonly Stopwatch _loadingClock = new Stopwatch();

        public ActionButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = Palette.Bg;
            ForeColor = Palette.Text;
            Cursor = Cursors.Hand;
            TabStop = true;
            AccessibleRole = AccessibleRole.PushButton;
            Height = 48;
            Font = ButtonFont();
            _loadingTimer = new System.Windows.Forms.Timer();
            _loadingTimer.Interval = 80;
            _loadingTimer.Tick += delegate
            {
                if (!AnimationsEnabled()) _loadingTimer.Stop();
                Invalidate();
            };
        }

        public bool Loading
        {
            get { return _loading; }
            set
            {
                if (_loading == value) return;
                _loading = value;
                if (value) _loadingClock.Restart(); else _loadingClock.Reset();
                UpdateLoadingTimer();
                AccessibleDescription = value ? L.T("busyAccessible") : null;
                Invalidate();
            }
        }

        void UpdateLoadingTimer()
        {
            _loadingTimer.Enabled = _loading && Visible && AnimationsEnabled();
        }

        internal static bool AnimationsEnabled()
        {
            bool enabled = false;
            return SystemParametersInfo(0x1042, 0, ref enabled, 0) && enabled;
        }

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool SystemParametersInfo(uint action, uint parameter,
            [MarshalAs(UnmanagedType.Bool)] ref bool value, uint flags);

        protected override void OnVisibleChanged(EventArgs e)
        {
            base.OnVisibleChanged(e);
            if (_loadingTimer != null) UpdateLoadingTimer();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) _loadingTimer.Dispose();
            base.Dispose(disposing);
        }

        static Font ButtonFont()
        {
            try
            {
                return new Font("Segoe UI Semibold", 11f, FontStyle.Regular, GraphicsUnit.Point);
            }
            catch (ArgumentException)
            {
                return new Font("Segoe UI", 11f, FontStyle.Bold, GraphicsUnit.Point);
            }
        }

        public bool Primary
        {
            get { return _primary; }
            set
            {
                _primary = value;
                if (value) _danger = false;
                Invalidate();
            }
        }

        public bool Danger
        {
            get { return _danger; }
            set
            {
                _danger = value;
                if (value) _primary = false;
                Invalidate();
            }
        }

        public void PerformClick()
        {
            if (Enabled) OnClick(EventArgs.Empty);
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            _hot = true;
            Invalidate();
            base.OnMouseEnter(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            _hot = false;
            _down = false;
            Invalidate();
            base.OnMouseLeave(e);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left) { _down = true; Invalidate(); }
            base.OnMouseDown(e);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            _down = false;
            Invalidate();
            base.OnMouseUp(e);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)
            {
                PerformClick();
                e.Handled = true;
            }
            base.OnKeyDown(e);
        }

        protected override void OnEnabledChanged(EventArgs e)
        {
            Invalidate();
            base.OnEnabledChanged(e);
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            if (_loading)
            {
                DrawLoader(e.Graphics);
                return;
            }
            Color bg;
            Color fg;
            Color border;
            if (!Enabled)
            {
                bg = Color.FromArgb(36, 36, 36);
                fg = Color.FromArgb(120, 120, 120);
                border = bg;
            }
            else if (_primary)
            {
                bg = _down ? Color.FromArgb(140, 196, 0) : (_hot ? Color.FromArgb(204, 255, 81) : Palette.Amber);
                fg = Palette.Ink;
                border = bg;
            }
            else if (_danger)
            {
                bg = _down ? Color.FromArgb(62, 25, 27) : (_hot ? Color.FromArgb(42, 24, 25) : Palette.Field);
                fg = Palette.Error;
                border = Color.FromArgb(107, 54, 57);
            }
            else
            {
                bg = _down ? Color.FromArgb(20, 20, 20) : (_hot ? Color.FromArgb(48, 48, 48) : Color.FromArgb(32, 32, 32));
                fg = Palette.Text;
                border = Color.FromArgb(68, 68, 68);
            }

            using (SolidBrush brush = new SolidBrush(bg))
                e.Graphics.FillRectangle(brush, ClientRectangle);
            if (Focused && Enabled) border = Palette.Amber;
            using (Pen pen = new Pen(border))
                e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
            TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, fg,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
        }

        void DrawLoader(Graphics graphics)
        {
            graphics.Clear(Palette.Field);
            using (Pen border = new Pen(Palette.Line))
                graphics.DrawRectangle(border, 0, 0, Width - 1, Height - 1);
            // A packet and its short trail travel along a fixed pixel track.
            // Only the lit cells change; the control never changes its size.
            const int count = 15;
            int pixel = Math.Max(3, (int)Math.Round(5 * graphics.DpiX / 96f));
            int gap = Math.Max(2, pixel / 2);
            int left = (Width - (count * (pixel + gap) - gap)) / 2;
            int top = (Height - pixel) / 2;
            bool animate = AnimationsEnabled();
            int head = animate ? (int)(_loadingClock.ElapsedMilliseconds / 80 % count) : count / 2;
            for (int i = 0; i < count; i++)
            {
                int distance = (head - i + count) % count;
                Color color = Palette.Line;
                if (distance == 0) color = Palette.Amber;
                else if (distance == 1) color = Color.FromArgb(125, 177, 0);
                else if (distance == 2) color = Color.FromArgb(70, 100, 12);
                using (SolidBrush brush = new SolidBrush(color))
                    graphics.FillRectangle(brush, left + i * (pixel + gap), top, pixel, pixel);
            }
        }

        protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
        protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
    }

    class BrandMark : Control
    {
        readonly Image _image;
        readonly Image[] _poses = new Image[5];
        readonly MascotMotion _motion = new MascotMotion();
        readonly System.Windows.Forms.Timer _animation;
        readonly Stopwatch _clock = new Stopwatch();
        public BrandMark()
        {
            using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("KillSwitch.Logo"))
            using (Image source = Image.FromStream(stream)) _image = new Bitmap(source);
            _poses[0] = _image;
            string[] names = { "ready", "bite", "snap", "release" };
            for (int i = 0; i < names.Length; i++)
            {
                using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("KillSwitch.Mascot." + names[i]))
                {
                    if (stream == null) continue;
                    using (Image source = Image.FromStream(stream)) _poses[i + 1] = new Bitmap(source);
                }
            }
            _animation = new System.Windows.Forms.Timer(); _animation.Interval = 20;
            _animation.Tick += delegate
            {
                if (!ActionButton.AnimationsEnabled()) { ResetMotion(); return; }
                if (_motion.Advance(_clock.ElapsedMilliseconds)) Invalidate();
                if (_motion.State == MascotMotion.Phase.Waiting || _motion.State == MascotMotion.Phase.Idle) _animation.Stop();
            };
            SetStyle(ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
            AccessibleName = L.T("mascot");
            TabStop = false;
        }
        public void BeginAction(bool enabling)
        {
            _motion.Begin(enabling, Visible && ActionButton.AnimationsEnabled());
            _clock.Restart();
            if (_motion.State != MascotMotion.Phase.Idle) { _motion.Advance(0); _animation.Start(); }
            Invalidate();
        }
        public void CompleteAction(bool success)
        {
            _motion.Complete(success, Visible && ActionButton.AnimationsEnabled());
            _clock.Restart();
            if (_motion.State == MascotMotion.Phase.Idle) _animation.Stop(); else _animation.Start();
            Invalidate();
        }
        void ResetMotion() { _motion.Reset(); _animation.Stop(); _clock.Reset(); Invalidate(); }
        protected override void OnVisibleChanged(EventArgs e)
        {
            base.OnVisibleChanged(e);
            if (!Visible && _animation != null) ResetMotion();
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.Clear(Palette.Bg);
            e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.NearestNeighbor;
            using (System.Drawing.Imaging.ImageAttributes attrs = new System.Drawing.Imaging.ImageAttributes())
            {
                attrs.SetColorKey(Color.FromArgb(0, 0, 0), Color.FromArgb(35, 35, 35));
                e.Graphics.DrawImage(_image, ClientRectangle, 100, 130, 1080, 940, GraphicsUnit.Pixel, attrs);
                Image pose = _poses[_motion.Frame];
                if (_motion.Frame != 0 && pose != null)
                {
                    // Pin the original ears, hair, nose and outer head. Generated frames
                    // supply only the lower jaw/cable and two small eye interiors.
                    DrawPoseRegion(e.Graphics, pose, attrs, new RectangleF(130, 760, 1020, 310));
                    DrawPoseRegion(e.Graphics, pose, attrs, new RectangleF(390, 600, 190, 160));
                    DrawPoseRegion(e.Graphics, pose, attrs, new RectangleF(680, 600, 190, 160));
                    DrawPoseRegion(e.Graphics, _image, attrs, new RectangleF(585, 720, 85, 70));
                }
            }
        }
        void DrawPoseRegion(Graphics graphics, Image pose, System.Drawing.Imaging.ImageAttributes attributes, RectangleF source)
        {
            Rectangle destination = Rectangle.Round(new RectangleF((source.X - 100) / 1080f * Width, (source.Y - 130) / 940f * Height,
                source.Width / 1080f * Width, source.Height / 940f * Height));
            // Clear old pixels in the animated region before painting the next pose.
            using (SolidBrush brush = new SolidBrush(Palette.Bg)) graphics.FillRectangle(brush, destination);
            graphics.DrawImage(pose, destination, source.X / 1280f * pose.Width, source.Y / 1280f * pose.Height,
                source.Width / 1280f * pose.Width, source.Height / 1280f * pose.Height, GraphicsUnit.Pixel, attributes);
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) { _animation.Dispose(); foreach (Image pose in _poses) if (pose != null) pose.Dispose(); }
            base.Dispose(disposing);
        }
    }

    class MainForm : Form
    {
        readonly Label _kicker;
        readonly BrandMark _brand;
        readonly Label _title;
        readonly Label _tagline;
        readonly ActionButton _refresh;
        readonly ActionButton _off;
        readonly System.Windows.Forms.Timer _timer;
        readonly Lamp _lamp;
        readonly Label _state;
        readonly Label _detail;
        readonly Label _server;
        readonly IpBox _ip;
        readonly ActionButton _button;
        readonly Label _meta;
        readonly Label _error;
        readonly ActionButton _help;
        readonly HelpPanel _helpPanel;
        readonly ActionButton _language;
        readonly ContextMenuStrip _languageMenu;
        readonly Label _vpnCaption;
        readonly ActionButton _vpnPicker;
        readonly ContextMenuStrip _vpnMenu;
        readonly Label _connection;
        readonly ActionButton _install;
        readonly ActionButton _diagnose;
        readonly NotifyIcon _tray;
        readonly ContextMenuStrip _trayMenu;
        Icon _trayIcon;
        string _chosenGuid = "";
        string _chosenName = "";
        string _internetKey = "internetUnknown";
        bool _exit;
        RunResult _lastResult;

        readonly Font _semibold;
        bool _busy;
        bool _polling;
        int _operationVersion;
        bool _known;
        bool _on;
        bool _degraded;
        readonly string _preview;
        bool _dirty;
        bool _suppress;
        bool _fitting;
        string _activeIp = "";

        public MainForm(string preview)
        {
            _preview = preview;
            DoubleBuffered = true;
            _semibold = MakeSemibold(18f);
            Text = "Kill Switch";
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Palette.Bg;
            ForeColor = Palette.Text;
            Font = new Font("Segoe UI", 10f);
            ClientSize = new Size(520, 690);
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96f, 96f);
            Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
            _brand = new BrandMark();
            _title = MakeLabel("KILL SWITCH", new Font("Consolas", 25f, FontStyle.Bold), Palette.Text);
            _tagline = MakeLabel(L.T("tagline"), new Font("Segoe UI", 10f), Palette.Muted);
            _refresh = new ActionButton();
            _refresh.Text = L.T("check");
            _refresh.Font = new Font("Segoe UI", 9f);
            _refresh.Click += delegate { if (!_busy) Begin("Status", null); };
            _off = new ActionButton();
            _off.Text = L.T("remove");
            _off.Font = new Font("Segoe UI", 9f);
            _off.Click += delegate { if (!_busy) Begin("Off", null); };
            _off.Visible = false;
            _timer = new System.Windows.Forms.Timer();
            _timer.Interval = 15000;
            _timer.Tick += delegate { if (!_busy && !_polling) Begin("Status", null, true); };

            _kicker = MakeLabel(L.T("kicker"), new Font("Consolas", 9f, FontStyle.Bold), Palette.Amber);
            _lamp = new Lamp();
            _state = MakeLabel(L.T("checking"), _semibold, Palette.Text);
            _detail = MakeLabel(L.T("checkingDetail"), new Font("Segoe UI", 10.5f), Palette.Muted);
            _server = MakeLabel(L.T("server"), new Font("Segoe UI", 9.5f), Palette.Muted);
            _ip = new IpBox();
            _button = new ActionButton();
            _button.Text = L.T("checkingAction");
            _button.Loading = true;
            _button.Enabled = false;
            _meta = MakeLabel("", new Font("Segoe UI", 9.5f), Palette.Muted);
            _error = MakeLabel("", new Font("Segoe UI", 9.5f), Palette.Error);
            _help = new ActionButton();
            _help.Text = "?";
            _help.Font = new Font("Consolas", 12f, FontStyle.Bold);
            _help.AccessibleName = L.T("about");
            _helpPanel = new HelpPanel();
            _helpPanel.Visible = false;
            _helpPanel.CloseRequested += delegate { HideHelp(); };
            _help.Click += delegate { ShowHelp(); };
            _language = new ActionButton();
            _language.BackColor = Palette.Field;
            _language.ForeColor = Palette.Text;
            _language.Font = new Font("Segoe UI", 8.5f);
            _languageMenu = new ContextMenuStrip();
            _languageMenu.BackColor = Palette.Field;
            _languageMenu.ForeColor = Palette.Text;
            _languageMenu.Items.Add(new ToolStripMenuItem(L.T("auto")) { Tag = "auto" });
            foreach (string code in L.SupportedCodes)
                _languageMenu.Items.Add(new ToolStripMenuItem(L.NativeName(code)) { Tag = code });
            _languageMenu.ItemClicked += delegate(object sender, ToolStripItemClickedEventArgs e)
            {
                L.Select((string)e.ClickedItem.Tag, _preview == null);
                RefreshLanguage();
            };
            _language.Click += delegate { _languageMenu.Show(_language, 0, _language.Height); };
            _vpnCaption = MakeLabel(L.T("vpnLabel"), new Font("Segoe UI", 9.5f), Palette.Muted);
            _vpnPicker = new ActionButton(); _vpnPicker.Font = new Font("Segoe UI", 10f);
            _vpnMenu = new ContextMenuStrip(); _vpnMenu.BackColor = Palette.Field; _vpnMenu.ForeColor = Palette.Text;
            _vpnPicker.Visible = false; _vpnCaption.Visible = false;
            _vpnPicker.Click += delegate { _vpnMenu.Show(_vpnPicker, 0, _vpnPicker.Height); };
            _connection = MakeLabel("", MakeSemibold(15f), Palette.Text);
            _install = new ActionButton(); _install.Font = new Font("Segoe UI", 9f);
            _install.Click += delegate
            {
                if (_preview != null || _busy) return;
                _install.Enabled = false;
                ThreadPool.QueueUserWorkItem(delegate
                {
                    string error = "";
                    try { ServiceSetup.LaunchInstall(); } catch (Exception ex) { error = ex.Message; }
                    if (!IsDisposed) BeginInvoke((Action)delegate { _install.Enabled = true; if (error.Length > 0) { _error.Text = L.Error(error); Fit(); } else Begin("Status", null); });
                });
            };
            _diagnose = new ActionButton(); _diagnose.Font = new Font("Segoe UI", 9f);
            _diagnose.Click += delegate { Diagnose(); };
            _trayMenu = new ContextMenuStrip();
            _tray = new NotifyIcon(); _tray.ContextMenuStrip = _trayMenu; _tray.Icon = Icon;
            _tray.Visible = _preview == null; _tray.DoubleClick += delegate { ShowWindow(); };

            _ip.Edit.TextChanged += OnIpChanged;
            _button.Click += OnAction;

            Controls.Add(_kicker);
            Controls.Add(_brand);
            Controls.Add(_title);
            Controls.Add(_tagline);
            Controls.Add(_refresh);
            Controls.Add(_off);
            Controls.Add(_lamp);
            Controls.Add(_state);
            Controls.Add(_detail);
            Controls.Add(_server);
            Controls.Add(_ip);
            Controls.Add(_button);
            Controls.Add(_meta);
            Controls.Add(_error);
            Controls.Add(_help);
            Controls.Add(_language);
            Controls.AddRange(new Control[] { _vpnCaption, _vpnPicker, _connection, _install, _diagnose });
            Controls.Add(_helpPanel);
            _refresh.Visible = false; _language.Visible = false; _diagnose.Visible = false; _meta.Visible = false;
            AttachOutsideHelp(this);
            _ip.Edit.TabIndex = 0;
            _button.TabIndex = 1;
            _refresh.TabIndex = 2;
            _off.TabIndex = 3;
            _help.TabIndex = 4;
            _language.TabIndex = 5;
            _vpnPicker.TabIndex = 0; _diagnose.TabIndex = 6; _install.TabIndex = 7;
            if (_preview == null)
            {
                try
                {
                    string saved = Path.Combine(ServiceBridge.DataDir, "server-ip.txt");
                    if (File.Exists(saved))
                    {
                        List<string> addresses = new List<string>();
                        foreach (string line in File.ReadAllLines(saved)) if (IsIp(line.Trim())) addresses.Add(line.Trim());
                        if (addresses.Count > 0) SetIp(string.Join(",", addresses.ToArray()));
                    }
                }
                catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
            RefreshLanguage();

            try
            {
                SendMessage(_ip.Edit.Handle, 0x1501, (IntPtr)1, L.T("example"));
            }
            catch { }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            try
            {
                int on = 1;
                DwmSetWindowAttribute(Handle, 20, ref on, 4);
                DwmSetWindowAttribute(Handle, 19, ref on, 4);
            }
            catch { }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            ActiveControl = _button;
            Fit();
            if (_preview != null)
            {
                if (_preview == "loading") return;
                RunResult sample = new RunResult();
                sample.Ok = sample.HasState = true;
                sample.On = _preview == "on";
                sample.Degraded = _preview == "degraded";
                sample.Ip = "203.0.113.42";
                sample.Tunnel = "AmneziaWG";
                sample.Adapters = "Ethernet, Wi-Fi";
                sample.ServiceAvailable = true; sample.VpnState = "UP";
                sample.Automatic = true;
                sample.SelectedGuid = "00000000-0000-0000-0000-000000000001";
                sample.Candidates = sample.SelectedGuid + "~" + Convert.ToBase64String(Encoding.UTF8.GetBytes("AmneziaWG")) + "~Up";
                if (_preview == "setup")
                {
                    sample.ServiceAvailable = false; sample.HasState = false; sample.Ok = false;
                    sample.Error = "KS:serviceMissing"; sample.VpnState = "UNSELECTED"; sample.SelectedGuid = ""; sample.Candidates = "";
                }
                if (sample.Degraded) sample.Error = "KS:newAdapter";
                Apply(sample);
                return;
            }
            Begin("Status", null);
            _timer.Start();
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.F1) { ShowHelp(); return true; }
            if (keyData == Keys.Escape) { HideHelp(); return true; }
            if (keyData == Keys.Enter && _button.Enabled && (_ip.Edit.Focused || _button.Focused))
            {
                _button.PerformClick();
                return true;
            }
            return base.ProcessCmdKey(ref msg, keyData);
        }
        void HideHelp()
        {
            if (!_helpPanel.Visible) return;
            Rectangle previous = _helpPanel.Bounds;
            _helpPanel.Visible = false;
            Invalidate(previous, true);
            _help.Invalidate();
            _help.Focus();
            Update();
        }
        void AttachOutsideHelp(Control parent)
        {
            foreach (Control child in parent.Controls)
            {
                if (child == _help || child == _helpPanel) continue;
                child.MouseDown += delegate { if (_helpPanel.Visible) HideHelp(); };
                AttachOutsideHelp(child);
            }
            if (parent == this) MouseDown += delegate { HideHelp(); };
        }

        void OnIpChanged(object sender, EventArgs e)
        {
            if (_suppress) return;
            _dirty = true;
            _error.Text = "";
            UpdateButton();
            Fit();
        }

        void OnAction(object sender, EventArgs e)
        {
            if (_busy) return;
            if (!_known)
            {
                Begin("Status", null);
                return;
            }
            if (_on && !_degraded && !IpChanged())
            {
                Begin("Off", null);
                return;
            }
            if (string.IsNullOrEmpty(_chosenGuid)) { _error.Text = L.T("selectVpn"); Fit(); return; }
            string[] ips = SplitIps(_ip.Edit.Text);
            if (ips.Length == 0)
            {
                _error.Text = L.T("needIp");
                Fit();
                return;
            }
            foreach (string ip in ips)
            {
                if (!IsIp(ip))
                {
                    _error.Text = string.Format(L.T("invalidIp"), ip);
                    Fit();
                    return;
                }
            }
            Begin("On", string.Join(",", ips));
        }

        void Begin(string action, string serverIp, bool background = false)
        {
            if (background && (_busy || _polling)) return;
            if (background) _polling = true;
            else _operationVersion++;
            int version = _operationVersion;
            string trustedGuid = _chosenGuid;
            if (!background)
            {
            if (action == "On" || action == "Off") _brand.BeginAction(action == "On");
            _language.Enabled = false;
            _vpnPicker.Enabled = false;
            _busy = true;
            _button.Loading = true;
            _refresh.Enabled = false;
            _off.Enabled = false;
            _button.Enabled = false;
            _ip.Edit.Enabled = false;
            _button.Text = action == "Status" ? L.T("checkingAction") : L.T("applying");
            _button.Danger = false;
            _button.Primary = false;
            _error.Text = "";
            Fit();
            }
            ThreadPool.QueueUserWorkItem(delegate
            {
                RunResult result;
                try
                {
                    result = ServiceBridge.Run(action, serverIp, trustedGuid);
                }
                catch (Exception ex)
                {
                    result = new RunResult();
                    result.Error = ex.Message;
                }
                if (IsDisposed) return;
                try
                {
                    BeginInvoke((Action)delegate
                    {
                        if (background)
                        {
                            _polling = false;
                            // A user action takes precedence over an older status snapshot.
                            if (version != _operationVersion || _busy) return;
                        }
                        if (!background && (action == "On" || action == "Off"))
                            _brand.CompleteAction(result.Ok && result.HasState && (action == "On" ? result.On : !result.On && !result.Degraded));
                        Apply(result, background);
                    });
                }
                catch (InvalidOperationException)
                {
                }
            });
        }

        void Apply(RunResult result, bool background = false)
        {
            if (IsDisposed) return;
            if (_lastResult != null && (_lastResult.VpnState != result.VpnState || _lastResult.SelectedGuid != result.SelectedGuid)) _internetKey = "internetUnknown";
            _lastResult = result;
            _busy = false;
            _language.Enabled = true;
            _vpnPicker.Enabled = true;
            _button.Loading = false;
            _refresh.Enabled = true;
            _off.Enabled = true;
            _ip.Edit.Enabled = true;
            _install.Visible = !result.ServiceAvailable;
            _install.Primary = !result.ServiceAvailable;
            _button.Visible = result.ServiceAvailable;
            if (!_dirty && !string.IsNullOrEmpty(result.SelectedGuid)) _chosenGuid = result.SelectedGuid;
            PopulateVpnMenu(result.Candidates);
            _connection.Text = ConnectionText(result);
            if (result.HasState)
            {
                _known = true;
                _on = result.On;
                _degraded = result.Degraded;
                _off.Visible = _degraded;
                _activeIp = result.Ip ?? "";
                if (!_dirty && (!background || _ip.Edit.Text != Pretty(_activeIp))) SetIp(_activeIp);
                _state.Text = _degraded ? L.T("incomplete") : (_on ? L.T("on") : L.T("off"));
                _lamp.SetColor(_on ? Palette.Amber : Color.FromArgb(120, 120, 120));
                if (_on)
                    _detail.Text = L.T("onDetail");
                else
                    _detail.Text = _degraded ? L.T("incompleteDetail") : L.T("offDetail");
                if (_degraded) _lamp.SetColor(Palette.Error);
                _meta.Text = BuildMeta(result);
            }
            else
            {
                _known = false;
                _lamp.SetColor(Palette.Error);
                _state.Text = L.T("unknown");
                _detail.Text = L.T("unknownDetail");
            }
            _error.Text = L.Error(result.Error);
            if (!result.ServiceAvailable)
            {
                _state.Text = L.T("setupTitle"); _detail.Text = L.T("setupDetail");
                if (result.Error == "KS:serviceMissing") _error.Text = "";
            }
            if (!string.IsNullOrEmpty(result.MonitorError)) _error.Text = L.Error(result.MonitorError);
            UpdateTray(result);
            UpdateButton();
            Fit();
        }

        void UpdateButton()
        {
            if (_busy)
            {
                _button.Text = L.T("wait");
                _button.Danger = false;
                _button.Primary = false;
                _button.Enabled = false;
                return;
            }
            if (!_known)
            {
                _button.Text = L.T("check");
                _button.Danger = false;
                _button.Primary = true;
                _button.Enabled = true;
                return;
            }
            if (_degraded || (_on && IpChanged()))
            {
                _button.Text = _degraded ? L.T("restore") : L.T("applyIps");
                _button.Danger = false;
                _button.Primary = true;
            }
            else if (_on)
            {
                _button.Text = L.T("disable");
                _button.Primary = false;
                _button.Danger = true;
            }
            else
            {
                _button.Text = L.T("enable");
                _button.Danger = false;
                _button.Primary = true;
            }
            _button.Enabled = true;
        }

        bool IpChanged()
        {
            if (!_known || !_on) return false;
            return !string.Equals(Canon(_ip.Edit.Text), Canon(_activeIp), StringComparison.Ordinal) ||
                (_lastResult != null && ((!_lastResult.Automatic && _lastResult.ServiceAvailable) || !string.Equals(_chosenGuid, _lastResult.SelectedGuid, StringComparison.OrdinalIgnoreCase)));
        }

        void SetIp(string ip)
        {
            _suppress = true;
            _ip.Edit.Text = Pretty(ip);
            _ip.Edit.SelectionStart = _ip.Edit.TextLength;
            _ip.Edit.SelectionLength = 0;
            _suppress = false;
            _dirty = false;
        }

        static string BuildMeta(RunResult result)
        {
            string tunnel = string.IsNullOrEmpty(result.Tunnel) ? "" : result.Tunnel.Replace("|", ", ");
            string adapters = string.IsNullOrEmpty(result.Adapters) ? "" : result.Adapters.Replace("|", ", ");
            if (adapters.Length == 0) adapters = L.T("none");
            if (tunnel.Length == 0)
                return string.Format(L.T("metaMissing"), adapters);
            return string.Format(L.T("meta"), tunnel, adapters);
        }

        void Fit()
        {
            if (_fitting) return;
            _fitting = true;
            int pad = Px(32);
            int x = pad;
            int w = ClientSize.Width - pad * 2;
            int y = Px(180);
            _brand.SetBounds(x, Px(22), Px(126), Px(112));
            _language.SetBounds(ClientSize.Width - Px(215), Px(14), Px(160), Px(24));
            _help.SetBounds(ClientSize.Width - Px(44), Px(14), Px(28), Px(28));
            int titleX = x + Px(146);
            _title.SetBounds(titleX, Px(39), Math.Min(w - Px(146), _help.Left - titleX - Px(8)), Px(44));
            _tagline.SetBounds(x + Px(148), Px(91), w - Px(148), Px(48));

            _kicker.SetBounds(x, y, w, Measure(_kicker, w));
            _refresh.SetBounds(ClientSize.Width - pad - Px(98), y - Px(7), Px(98), Px(30));
            y = _kicker.Bottom + Px(7);
            _connection.SetBounds(x, y, w, Measure(_connection, w));
            y = _connection.Bottom + Px(20);

            int stateH = Measure(_state, w - Px(26));
            _state.SetBounds(x + Px(26), y, w - Px(26), stateH);
            _lamp.SetBounds(x, y + Math.Max(0, (stateH - Px(16)) / 2), Px(16), Px(16));
            y = _state.Bottom + Px(8);

            _detail.SetBounds(x, y, w, Measure(_detail, w));
            y = _detail.Bottom + Px(18);
            if (_vpnPicker.Visible)
            {
                _vpnCaption.SetBounds(x, y, w, Measure(_vpnCaption, w)); y = _vpnCaption.Bottom + Px(6);
                _vpnPicker.SetBounds(x, y, w, Px(36)); y = _vpnPicker.Bottom + Px(8);
            }

            _server.SetBounds(x, y, w, Measure(_server, w));
            y = _server.Bottom + Px(8);
            _ip.SetBounds(x, y, w, Px(48));
            y = _ip.Bottom + Px(14);
            if (_button.Visible) { _button.SetBounds(x, y, w, Px(52)); y = _button.Bottom + Px(18); }
            else _button.SetBounds(x, y, w, 0);
            if (_off.Visible) { _off.SetBounds(x, y, w, Px(34)); y = _off.Bottom + Px(16); }

            int metaH = Measure(_meta, w);
            if (_meta.Visible && metaH > 0)
            {
                _meta.SetBounds(x, y, w, metaH);
                y = _meta.Bottom + Px(10);
            }
            else
            {
                _meta.SetBounds(x, y, w, 0);
            }

            int errH = Measure(_error, w);
            if (errH > 0)
            {
                _error.SetBounds(x, y, w, errH);
                y = _error.Bottom + Px(10);
            }
            else
            {
                _error.SetBounds(x, y, w, 0);
            }

            if (_install.Visible) { _install.SetBounds(x, y, w, Px(38)); y = _install.Bottom + Px(10); }
            y += Px(18);

            AutoScroll = true;
            AutoScrollMinSize = new Size(0, y);
            int height = Math.Min(y, Screen.FromControl(this).WorkingArea.Height - Px(60));
            if (ClientSize.Height != height)
                ClientSize = new Size(ClientSize.Width, height);
            _fitting = false;
            Invalidate();
            _help.BringToFront();
            if (_helpPanel.Visible) _helpPanel.BringToFront();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            using (Pen line = new Pen(Palette.Line))
            {
                e.Graphics.DrawLine(line, Px(32), Px(163), ClientSize.Width - Px(32), Px(163));
                for (int x = Px(32); x < ClientSize.Width - Px(32); x += Px(12))
                    e.Graphics.DrawLine(line, x, Px(155), x, Px(158));
            }
        }

        int Px(int value)
        {
            using (Graphics graphics = CreateGraphics()) return (int)Math.Round(value * graphics.DpiX / 96f);
        }

        void ShowHelp()
        {
            if (_helpPanel.Visible) { HideHelp(); return; }
            _helpPanel.SetContent(L.T("helpTitle"), L.T("help"), ClientSize.Width - Px(40), ClientSize.Height - Px(72));
            _helpPanel.Location = new Point(Px(20), Px(54));
            _helpPanel.Visible = true; _helpPanel.BringToFront(); _helpPanel.Focus();
        }

        void PopulateVpnMenu(string candidates)
        {
            _vpnMenu.Items.Clear();
            int active = 0; string activeGuid = "", activeName = ""; bool found = false;
            foreach (string row in (candidates ?? "").Split('|'))
            {
                string[] parts = row.Split('~'); Guid parsed;
                if (parts.Length != 3 || !Guid.TryParse(parts[0], out parsed)) continue;
                string guid = parsed.ToString(), name;
                try { name = Encoding.UTF8.GetString(Convert.FromBase64String(parts[1])); } catch (FormatException) { continue; }
                if (parts[2] == "Up") { active++; activeGuid = guid; activeName = name; }
                if (string.Equals(guid, _chosenGuid, StringComparison.OrdinalIgnoreCase)) { _chosenName = name; found = true; }
                ToolStripMenuItem item = new ToolStripMenuItem(name + " · " + parts[2]);
                item.Checked = string.Equals(guid, _chosenGuid, StringComparison.OrdinalIgnoreCase);
                item.Click += delegate
                {
                    _chosenGuid = guid; _chosenName = name; _dirty = true;
                    _vpnPicker.Text = name + " ▾"; _connection.Text = name; _error.Text = ""; UpdateButton(); Fit();
                };
                _vpnMenu.Items.Add(item);
            }
            if (string.IsNullOrEmpty(_chosenGuid) && active == 1) { _chosenGuid = activeGuid; _chosenName = activeName; found = true; }
            _vpnPicker.Visible = _vpnMenu.Items.Count > 0 && (active != 1 || !found);
            _vpnCaption.Visible = _vpnPicker.Visible;
            _vpnPicker.Text = string.IsNullOrEmpty(_chosenName) ? L.T("selectVpn") : _chosenName + " ▾";
        }

        string ConnectionText(RunResult result)
        {
            string vpn = result.VpnState == "UP" ? "vpnUp" : result.VpnState == "DOWN" ? "vpnDown" : result.VpnState == "MISSING" ? "vpnMissing" : "vpnUnselected";
            return string.IsNullOrEmpty(_chosenName) ? L.T("vpnUnselected") : _chosenName + (result.VpnState == "MISSING" ? " · " + L.T("vpnMissing") : "");
        }

        void Diagnose()
        {
            if (_preview != null || _lastResult == null || !_diagnose.Enabled) return;
            _diagnose.Enabled = false; _diagnose.Loading = true;
            RunResult status = _lastResult;
            ThreadPool.QueueUserWorkItem(delegate
            {
                string path = "", error = ""; bool reachable = false;
                try { path = Diagnostics.Save(status, out reachable); } catch (Exception ex) { error = ex.Message; }
                if (IsDisposed) return;
                BeginInvoke((Action)delegate
                {
                    _diagnose.Enabled = true; _diagnose.Loading = false;
                    if (error.Length == 0)
                    {
                        _internetKey = reachable ? "internetReachable" : "internetUnreachable";
                        _connection.Text = ConnectionText(_lastResult); Fit();
                        Process.Start(new ProcessStartInfo("notepad.exe", "\"" + path + "\"") { UseShellExecute = true });
                    }
                    else { _error.Text = L.Error(error); Fit(); }
                });
            });
        }

        void RefreshTrayMenu()
        {
            _trayMenu.Items.Clear();
            _trayMenu.Items.Add(L.T("showWindow"), null, delegate { ShowWindow(); });
            _trayMenu.Items.Add(L.T("enable"), null, delegate { ShowWindow(); if (!_busy && !_on) OnAction(this, EventArgs.Empty); });
            _trayMenu.Items.Add(L.T("disable"), null, delegate { if (!_busy && _on) Begin("Off", null); });
            _trayMenu.Items.Add(L.T("exitUi"), null, delegate { _exit = true; Close(); });
        }
        void ShowWindow() { Show(); WindowState = FormWindowState.Normal; Activate(); }
        string _trayState = "";
        void UpdateTray(RunResult result)
        {
            bool warning = !result.HasState || result.Degraded || result.VpnState == "MISSING" || !string.IsNullOrEmpty(result.MonitorError);
            string state = warning ? "warning" : result.On ? "on" : "off";
            string label = L.T(warning ? "attention" : result.On ? "on" : "off");
            _tray.Text = ("Kill Switch · " + label).Substring(0, Math.Min(63, ("Kill Switch · " + label).Length));
            if (_trayState != state)
            {
                using (Bitmap bitmap = Icon.ToBitmap())
                using (Graphics graphics = Graphics.FromImage(bitmap))
                using (SolidBrush brush = new SolidBrush(warning ? Palette.Error : result.On ? Palette.Amber : Palette.Muted))
                {
                    graphics.FillRectangle(brush, bitmap.Width - 10, bitmap.Height - 10, 10, 10);
                    IntPtr handle = bitmap.GetHicon();
                    Icon next;
                    try { next = (Icon)Icon.FromHandle(handle).Clone(); } finally { DestroyIcon(handle); }
                    _tray.Icon = next; if (_trayIcon != null) _trayIcon.Dispose(); _trayIcon = next;
                }
                if (_trayState.Length > 0 && warning && _preview == null)
                    _tray.ShowBalloonTip(5000, "Kill Switch", L.T("attention"), ToolTipIcon.Warning);
                _trayState = state;
            }
        }
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (!_exit && _preview == null && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }
            base.OnFormClosing(e);
        }
        [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr icon);

        void RefreshLanguage()
        {
            _languageMenu.Items[0].Text = L.T("auto");
            _language.Text = (L.Preference == "auto" ? L.T("auto") : L.NativeName(L.Preference)) + " ▾";
            foreach (ToolStripMenuItem item in _languageMenu.Items) item.Checked = (string)item.Tag == L.Preference;
            _language.AccessibleName = L.T("language");
            _vpnCaption.Text = L.T("vpnLabel");
            _vpnPicker.Text = string.IsNullOrEmpty(_chosenName) ? L.T("selectVpn") : _chosenName + " ▾";
            _install.Text = L.T("installService");
            _diagnose.Text = L.T("diagnose");
            RefreshTrayMenu();
            _tagline.Text = L.T("tagline");
            _kicker.Text = L.T("kicker");
            _refresh.Text = L.T("check");
            _off.Text = L.T("remove");
            _server.Text = L.T("server");
            _ip.Edit.AccessibleName = L.T("ipAccessible");
            _brand.AccessibleName = L.T("mascot");
            _help.AccessibleName = L.T("about");
            HideHelp();


            SendMessage(_ip.Edit.Handle, 0x1501, (IntPtr)1, L.T("example"));
            if (!_busy && _lastResult != null) Apply(_lastResult, true);
            else
            {
                _state.Text = L.T("checking");
                _detail.Text = L.T("checkingDetail");
                _button.Text = L.T("checkingAction");
                Fit();
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { _timer.Dispose(); _helpPanel.Dispose(); _languageMenu.Dispose(); _vpnMenu.Dispose(); _tray.Dispose(); _trayMenu.Dispose(); if (_trayIcon != null) _trayIcon.Dispose(); }
            base.Dispose(disposing);
        }

        static int Measure(Label label, int width)
        {
            if (string.IsNullOrEmpty(label.Text) || width <= 0) return 0;
            Size size = TextRenderer.MeasureText(label.Text, label.Font, new Size(width, int.MaxValue),
                TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl);
            return size.Height + 2;
        }

        static Label MakeLabel(string text, Font font, Color color)
        {
            Label label = new Label();
            label.Text = text;
            label.Font = font;
            label.ForeColor = color;
            label.BackColor = Palette.Bg;
            label.AutoSize = false;
            label.UseMnemonic = false;
            return label;
        }

        static Font MakeSemibold(float size)
        {
            try
            {
                return new Font("Segoe UI Semibold", size, FontStyle.Regular, GraphicsUnit.Point);
            }
            catch (ArgumentException)
            {
                return new Font("Segoe UI", size, FontStyle.Bold, GraphicsUnit.Point);
            }
        }

        static string[] SplitIps(string text)
        {
            if (string.IsNullOrWhiteSpace(text)) return new string[0];
            return text.Split(new char[] { ',', ';', ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
        }

        static string Canon(string text)
        {
            string[] parts = SplitIps(text ?? "");
            for (int i = 0; i < parts.Length; i++) parts[i] = parts[i].Trim();
            Array.Sort(parts, StringComparer.Ordinal);
            return string.Join(",", parts);
        }

        static string Pretty(string ip)
        {
            if (string.IsNullOrEmpty(ip)) return "";
            return ip.Replace(",", ", ");
        }

        static bool IsIp(string value)
        {
            string[] parts = value.Trim().Split('.');
            if (parts.Length != 4) return false;
            foreach (string part in parts)
            {
                int n;
                if (!int.TryParse(part, out n)) return false;
                if (part != n.ToString()) return false;
                if (n < 0 || n > 255) return false;
            }
            return true;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, string lParam);

        [DllImport("dwmapi.dll")]
        static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
    }

    static class Program
    {
        static Mutex _mutex;

        [STAThread]
        static void Main(string[] args)
        {
            L.Initialize();
            if (args.Length > 0 && (args[0] == "--install-service" || args[0] == "--remove-service"))
            {
                try
                {
                    if (args[0] == "--install-service" && args.Length == 2) ServiceSetup.Install(args[1]);
                    else if (args[0] == "--remove-service") ServiceSetup.Remove();
                    else throw new ArgumentException("Invalid setup arguments");
                }
                catch (Exception ex) { MessageBox.Show(L.Error(ex.Message), "Kill Switch", MessageBoxButtons.OK, MessageBoxIcon.Error); Environment.ExitCode = 1; }
                return;
            }
            if (args.Length >= 4 && args[0] == "--render") L.Select(args[3], false);
            if (args.Length >= 3 && args[0] == "--render")
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                using (MainForm form = new MainForm(args[1]))
                {
                    form.Show();
                    Application.DoEvents();
                    using (Bitmap bitmap = new Bitmap(form.Width, form.Height))
                    { form.DrawToBitmap(bitmap, new Rectangle(Point.Empty, bitmap.Size)); bitmap.Save(args[2]); }
                    form.Close();
                }
                return;
            }
            bool created;
            _mutex = new Mutex(true, @"Local\VpnKillSwitchUi", out created);
            if (!created)
            {
                ActivateOther();
                return;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm(null));
        }

        static void ActivateOther()
        {
            IntPtr hwnd = FindWindow(null, "Kill Switch");
            if (hwnd == IntPtr.Zero) return;
            ShowWindow(hwnd, 9);
            SetForegroundWindow(hwnd);
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr FindWindow(string className, string windowName);

        [DllImport("user32.dll")]
        static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    }
}

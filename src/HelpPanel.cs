using System;
using System.Drawing;
using System.Windows.Forms;

namespace KillSwitch
{
    class HelpPanel : Panel
    {
        readonly Label _heading;
        readonly Label _body;
        readonly Panel _scroll;
        readonly ActionButton _close;
        public event EventHandler CloseRequested;
        public HelpPanel()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Palette.Field;
            Padding = new Padding(18);
            TabStop = true;
            _heading = new Label { ForeColor = Palette.Text, BackColor = Palette.Field, Font = new Font("Segoe UI", 12f, FontStyle.Bold) };
            _body = new Label { ForeColor = Palette.Text, BackColor = Palette.Field, Font = new Font("Segoe UI", 10f), UseMnemonic = false };
            _close = new ActionButton { Text = "×", Size = new Size(30,30), AccessibleName = "Close" };
            _close.Click += delegate { if (CloseRequested != null) CloseRequested(this, EventArgs.Empty); };
            _scroll = new Panel { AutoScroll = true, BackColor = Palette.Field };
            _scroll.Controls.Add(_body);
            Controls.AddRange(new Control[] { _heading, _scroll, _close });
        }
        public void SetContent(string heading, string text, int width, int maximumHeight)
        {
            Width = width; _heading.Text = heading; _body.Text = text;
            _heading.SetBounds(18,18,width-76,30);
            _close.SetBounds(width-44,10,30,30);
            int bodyHeight = TextRenderer.MeasureText(text,_body.Font,new Size(width-40,int.MaxValue),TextFormatFlags.WordBreak|TextFormatFlags.NoPrefix|TextFormatFlags.TextBoxControl).Height+8;
            Height = Math.Min(bodyHeight+76,maximumHeight);
            _scroll.SetBounds(18,58,width-36,Height-76);
            int bodyWidth=width-40-(bodyHeight>Height-76?SystemInformation.VerticalScrollBarWidth:0);
            bodyHeight=TextRenderer.MeasureText(text,_body.Font,new Size(bodyWidth,int.MaxValue),TextFormatFlags.WordBreak|TextFormatFlags.NoPrefix|TextFormatFlags.TextBoxControl).Height+8;
            _body.SetBounds(0,0,bodyWidth,bodyHeight);
        }
        protected override void OnPaint(PaintEventArgs e)
        { base.OnPaint(e); using(Pen border = new Pen(Palette.Line))e.Graphics.DrawRectangle(border,0,0,Width-1,Height-1); }
    }
}

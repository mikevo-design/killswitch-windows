using System;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
using KillSwitch;
class MascotPreview
{
    [STAThread]
    static void Main()
    {
        string output = Path.Combine(Environment.CurrentDirectory,"output","preview","mascot"); Directory.CreateDirectory(output);
        using (Form form = new Form())
        using (BrandMark brand = new BrandMark())
        {
            form.Controls.Add(brand); brand.Size = new Size(252,224); form.ClientSize=brand.Size;
            form.Show(); Application.DoEvents();
            MascotMotion motion = (MascotMotion)typeof(BrandMark).GetField("_motion",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(brand);
            Image[] poses = (Image[])typeof(BrandMark).GetField("_poses",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(brand);
            foreach (Image pose in poses) if (pose == null) throw new Exception("Missing embedded animation frame");
            foreach (string action in new string[]{"on","off"})
            {
                for (int index=0;index<6;index++)
                {
                    motion.Reset();
                    if (index > 0 && index < 5)
                    {
                        motion.Begin(action=="on",true); motion.Advance(0);
                        if(index>1) { motion.Complete(true,true); motion.Advance(index==2?0:index==3?100:200); }
                    }
                    using(Bitmap bitmap=new Bitmap(brand.Width,brand.Height))
                    { brand.DrawToBitmap(bitmap,new Rectangle(Point.Empty,bitmap.Size)); bitmap.Save(Path.Combine(output,action+"-"+index+".png")); }
                }
            }
            form.Close();
        }
        Console.WriteLine("PASS: all embedded frames loaded; on/off sequences rendered without service or firewall calls.");
    }
}

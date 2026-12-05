using System;
using System.IO;
using System.Text;
using System.Windows.Media.Imaging;
class MascotGif
{
    [STAThread]
    static void Main()
    {
        string folder=Path.Combine(Environment.CurrentDirectory,"output","preview","mascot");
        foreach(string action in new string[]{"on","off"})
        {
            GifBitmapEncoder encoder=new GifBitmapEncoder();
            int[] delays={65,8,8,10,9,65};
            for(int i=0;i<6;i++)
            {
                BitmapFrame source=BitmapFrame.Create(new Uri(Path.Combine(folder,action+"-"+i+".png")),BitmapCreateOptions.PreservePixelFormat,BitmapCacheOption.OnLoad);
                BitmapMetadata metadata=new BitmapMetadata("gif");
                metadata.SetQuery("/grctlext/Delay",(ushort)delays[i]);
                metadata.SetQuery("/grctlext/Disposal",(byte)2);
                if(i==0)
                {
                    metadata.SetQuery("/appext/application",Encoding.ASCII.GetBytes("NETSCAPE2.0"));
                    metadata.SetQuery("/appext/data",new byte[]{3,1,0,0,0});
                }
                encoder.Frames.Add(BitmapFrame.Create(source,source.Thumbnail,metadata,source.ColorContexts));
            }
            using(FileStream stream=File.Create(Path.Combine(folder,action+".gif")))encoder.Save(stream);
        }
    }
}

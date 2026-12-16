using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Collections.Generic;
using System.Text.RegularExpressions;

public sealed class PixelReading {
    public string Text;
    public string Colour;
    public string Status = "none";
    public Rectangle Bounds;
    public double Error;
    public bool Weak;
    public int Threshold;
}

public static class NumberImage {
    static readonly string[] Glyphs = {
        "0:.###./#...#/#...#/#...#/#...#/#...#/#...#/.###.",
        "1:..#../.##../..#../..#../..#../..#../..#../.###.",
        "2:.###./#...#/....#/...#./..#../.#.../#..../#####",
        "3:.##./#..#/...#/.##./...#/...#/#..#/.##.",
        "4:#.../#.../#.../#.#./#.#./####/..#./..#.",
        "5:#####/#..../#..../####./....#/....#/#...#/.###.",
        "5:####/#.../#.../###./...#/...#/#..#/.##.",
        "6:.###./#..../#..../####./#...#/#...#/#...#/.###.",
        "6:.##./#.../#.../###./#..#/#..#/#..#/.##.",
        "7:####/#..#/...#/..#./..#./.#../.#../#...",
        "8:.###./#...#/#...#/.###./#...#/#...#/#...#/.###.",
        "8:.##./#..#/#..#/.##./#..#/#..#/#..#/.##.",
        "9:.###./#...#/#...#/.####/....#/....#/....#/.###.",
        "9:.##./#..#/#..#/.###/...#/...#/#..#/.##.",
        "K:#..../#..#./#..#./.##../.##../#..#./#...#/#...#",
        "M:#....#/##..##/#.##.#/#.##.#/#....#/#....#/#....#/#....#"
    };
    sealed class Template { public char Letter; public double[] Pixels; public double Aspect; }
    sealed class Match { public char Letter; public double Error = 1; public double Margin; }
    static readonly List<Template> Templates = MakeTemplates();

    static bool IsInk(Color c, int colour, int threshold) {
        int max=Math.Max(c.R,Math.Max(c.G,c.B)), min=Math.Min(c.R,Math.Min(c.G,c.B));
        // A quantity has one foreground colour. Shadows are never merged into it.
        if(colour==0) return min>=threshold && max-min<=Math.Max(18,max*0.14);
        if(colour==1) return Math.Min(c.R,c.G)>=threshold && c.B<Math.Min(c.R,c.G)*0.55;
        return c.G>=threshold && c.R<c.G*0.65 && c.B<c.G*0.85;
    }
    static double[] Normalize(bool[,] pixels, Rectangle rect) {
        var result=new double[640];
        for(int y=0;y<32;y++) for(int x=0;x<20;x++) {
            double ink=0;
            for(int sy=0;sy<4;sy++) for(int sx=0;sx<4;sx++) {
                int px=rect.Left+Math.Min(rect.Width-1,(int)((x+(sx+0.5)/4)*rect.Width/20));
                int py=rect.Top+Math.Min(rect.Height-1,(int)((y+(sy+0.5)/4)*rect.Height/32));
                if(pixels[px,py]) ink++;
            }
            result[y*20+x]=ink/16;
        }
        return result;
    }
    static Rectangle InkBounds(bool[,] pixels, Rectangle region) {
        int l=region.Right,r=-1,t=region.Bottom,b=-1;
        for(int y=region.Top;y<region.Bottom;y++) for(int x=region.Left;x<region.Right;x++) if(pixels[x,y]) {
            l=Math.Min(l,x);r=Math.Max(r,x);t=Math.Min(t,y);b=Math.Max(b,y);
        }
        return r<l ? Rectangle.Empty : Rectangle.FromLTRB(l,t,r+1,b+1);
    }
    static List<Template> MakeTemplates() {
        var result=new List<Template>();
        foreach(string encoded in Glyphs) {
            string[] rows=encoded.Substring(2).Split('/');
            var bits=new bool[rows[0].Length,rows.Length];
            for(int y=0;y<rows.Length;y++) for(int x=0;x<rows[0].Length;x++) bits[x,y]=rows[y][x]=='#';
            Rectangle bounds=InkBounds(bits,new Rectangle(0,0,rows[0].Length,rows.Length));
            result.Add(new Template {Letter=encoded[0],Pixels=Normalize(bits,bounds),Aspect=(double)bounds.Width/bounds.Height});
        }
        return result;
    }
    static double Difference(double[] observed,double[] expected) {
        double ordinary=0,aligned=0;
        for(int row=0;row<32;row++) {
            double best=1;
            for(int shift=-2;shift<=2;shift++) {
                double error=0;
                for(int x=0;x<20;x++) {
                    double reference=x+shift<0 || x+shift>=20 ? 0 : expected[row*20+x+shift];
                    error+=Math.Abs(observed[row*20+x]-reference)/20;
                }
                if(shift==0) ordinary+=error/32;
                best=Math.Min(best,error+Math.Abs(shift)*0.01);
            }
            aligned+=best/32;
        }
        // Small row shifts tolerate antialiasing and an outline obscuring an edge.
        return 0.35*ordinary+0.65*aligned;
    }
    static Match Classify(bool[,] mask,Rectangle rect,int colour,bool final) {
        double[] pixels=Normalize(mask,rect);
        var scores=new Dictionary<char,double>();
        foreach(Template template in Templates) {
            if(template.Letter=='K' && !(colour==0 && final)) continue;
            if(template.Letter=='M' && !(colour==2 && final)) continue;
            double aspect=(double)rect.Width/rect.Height/template.Aspect;
            if(aspect<0.55 || aspect>1.65) continue;
            double error=Difference(pixels,template.Pixels)+Math.Abs(Math.Log(aspect))*0.015;
            if(!scores.ContainsKey(template.Letter) || scores[template.Letter]>error) scores[template.Letter]=error;
        }
        var best=new Match();double second=1;
        foreach(var entry in scores) {
            if(entry.Value<best.Error) {second=best.Error;best.Error=entry.Value;best.Letter=entry.Key;}
            else second=Math.Min(second,entry.Value);
        }
        best.Margin=second-best.Error;
        return best;
    }
    static PixelReading Decode(bool[,] mask,List<Rectangle> runs,int start,int end,int top,int bottom,int colour,int threshold) {
        int height=bottom-top+1,n=end-start;
        var cost=new double[n+1];var text=new string[n+1];var weak=new bool[n+1];var errors=new double[n+1];
        for(int i=1;i<=n;i++) cost[i]=Double.PositiveInfinity;
        text[0]="";
        for(int i=0;i<n;i++) {
            if(text[i]==null) continue;
            // Merge up to three fragments of a shadow-broken character (notably K).
            for(int length=1;length<=3 && i+length<=n;length++) {
                Rectangle rect=InkBounds(mask,Rectangle.FromLTRB(runs[start+i].Left,top,runs[start+i+length-1].Right,bottom+1));
                if(rect.Width>height*1.05) break;
                if(rect.Height<height*0.65) continue;
                Match match=Classify(mask,rect,colour,i+length==n);
                if(match.Error>0.29) continue;
                double next=cost[i]+match.Error+0.10;
                if(next>=cost[i+length]) continue;
                cost[i+length]=next;text[i+length]=text[i]+match.Letter;
                errors[i+length]=errors[i]+match.Error;
                weak[i+length]=weak[i] || match.Error>0.23 || match.Margin<0.025;
            }
        }
        string value=text[n];
        if(value==null || !Regex.IsMatch(value,@"^\d+[KM]?$")) return null;
        // The user-defined colour convention supplies a missing suffix, never digits.
        if(colour==0 && !value.EndsWith("K")) value+="K";
        if(colour==2 && !value.EndsWith("M")) value+="M";
        return new PixelReading {Text=value,Colour=colour==0 ? "white" : colour==1 ? "yellow" : "green",
            Bounds=Rectangle.FromLTRB(runs[start].Left,top,runs[end-1].Right,bottom+1),Error=errors[n]/text[n].Length,Weak=weak[n],Threshold=threshold};
    }
    public static PixelReading Analyse(Bitmap source) {
        int w=source.Width,h=source.Height;
        if(w>1600 || h>600) return new PixelReading();
        var colours=new Color[w,h];
        for(int y=0;y<h;y++) for(int x=0;x<w;x++) colours[x,y]=source.GetPixel(x,y);
        var candidates=new List<PixelReading>();
        foreach(int colour in new[]{0,1,2}) foreach(int threshold in new[]{225,190,155,120}) {
            var mask=new bool[w,h];var rows=new int[h];
            for(int y=0;y<h;y++) for(int x=0;x<w;x++) if(IsInk(colours[x,y],colour,threshold)) {mask[x,y]=true;rows[y]++;}
            for(int y=0;y<h;) {
                if(rows[y]==0) {y++;continue;}
                int top=y;while(y<h && rows[y]>0) y++;
                int bottom=y-1,height=bottom-top+1;
                if(height<6 || height>96) continue;
                var runs=new List<Rectangle>();
                for(int x=0;x<w;) {
                    bool ink=false;for(int gy=top;gy<=bottom;gy++) ink|=mask[x,gy];
                    if(!ink) {x++;continue;}
                    int left=x;
                    while(x<w) {
                        ink=false;for(int gy=top;gy<=bottom;gy++) ink|=mask[x,gy];
                        if(!ink) break;x++;
                    }
                    runs.Add(Rectangle.FromLTRB(left,top,x,bottom+1));
                }
                int start=0;
                for(int i=1;i<=runs.Count;i++) {
                    if(i<runs.Count && runs[i].Left-runs[i-1].Right<=height*0.8) continue;
                    PixelReading reading=Decode(mask,runs,start,i,top,bottom,colour,threshold);
                    if(reading!=null) candidates.Add(reading);
                    start=i;
                }
            }
        }
        var clusters=new List<List<PixelReading>>();
        foreach(PixelReading candidate in candidates) {
            List<PixelReading> target=null;
            foreach(var cluster in clusters) {
                Rectangle overlap=Rectangle.Intersect(candidate.Bounds,cluster[0].Bounds);
                double minArea=Math.Min(candidate.Bounds.Width*candidate.Bounds.Height,cluster[0].Bounds.Width*cluster[0].Bounds.Height);
                if(candidate.Colour==cluster[0].Colour && overlap.Width*overlap.Height/minArea>0.45) {target=cluster;break;}
            }
            if(target==null) {target=new List<PixelReading>();clusters.Add(target);}
            target.Add(candidate);
        }
        var accepted=new List<PixelReading>();bool unclear=false;
        foreach(var cluster in clusters) {
            var groups=new Dictionary<string,List<PixelReading>>();
            foreach(var item in cluster) {
                if(!groups.ContainsKey(item.Text)) groups[item.Text]=new List<PixelReading>();
                groups[item.Text].Add(item);
            }
            List<PixelReading> winner=null;double bestSupport=0,runnerUp=0;
            foreach(var group in groups.Values) {
                double support=0;
                foreach(var item in group) support+=item.Weak ? 0.4 : 1.0;
                if(winner==null || support>bestSupport) {
                    runnerUp=Math.Max(runnerUp,bestSupport);bestSupport=support;winner=group;
                } else runnerUp=Math.Max(runnerUp,support);
            }
            double error=0;bool weak=false;
            foreach(var item in winner) {error+=item.Error;weak|=item.Weak;}
            error/=winner.Count;
            if(bestSupport<=runnerUp+0.25 || (winner.Count==1 && (weak || error>0.23))) {unclear=true;continue;}
            PixelReading chosen=winner[0];chosen.Error=error;chosen.Status="found";accepted.Add(chosen);
        }
        if(accepted.Count>1) return new PixelReading {Status="multiple"};
        if(accepted.Count==1 && !unclear) return accepted[0];
        return new PixelReading {Status=unclear ? "unclear" : "none"};
    }
    public static string ReadPixels(Bitmap source) {PixelReading reading=Analyse(source);return reading.Status=="found" ? reading.Text : null;}
    public static Bitmap Prepare(Bitmap source,bool isolateBrightText) {
        int scale=Math.Max(1,Math.Min(4,2400/Math.Max(source.Width,source.Height)));
        using(var filtered=new Bitmap(source.Width,source.Height)) {
            for(int y=0;y<source.Height;y++) for(int x=0;x<source.Width;x++) {
                Color c=source.GetPixel(x,y);
                bool ink=IsInk(c,0,155)||IsInk(c,1,155)||IsInk(c,2,155);
                filtered.SetPixel(x,y,isolateBrightText ? (ink ? Color.Black : Color.White) : c);
            }
            var result=new Bitmap(source.Width*scale+40,source.Height*scale+40);
            using(var g=Graphics.FromImage(result)) {
                g.Clear(Color.White);g.InterpolationMode=InterpolationMode.HighQualityBicubic;g.PixelOffsetMode=PixelOffsetMode.Half;
                g.DrawImage(filtered,new Rectangle(20,20,source.Width*scale,source.Height*scale),0,0,source.Width,source.Height,GraphicsUnit.Pixel);
            }
            return result;
        }
    }
}

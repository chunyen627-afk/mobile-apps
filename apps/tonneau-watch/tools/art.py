"""Generate the original 2x dial layers and optionally a Windows motion proof."""
import argparse
import math
from pathlib import Path
import subprocess
from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parents[1] / "Art"
S = 2
BRASS, GOLD, STEEL = "#9b6341", "#e2b77f", "#b4bdc1"

def surface(w, h, color=(0, 0, 0, 0)):
    return Image.new("RGBA", (w*S, h*S), color)

class Pen:
    def __init__(self, im):
        self.d = ImageDraw.Draw(im)

    def line(self, pts, color, width=1):
        self.d.line([(round(x*S), round(y*S)) for x,y in pts], fill=color, width=max(1,round(width*S)), joint="curve")

    def poly(self, pts, color):
        self.d.polygon([(round(x*S),round(y*S)) for x,y in pts], fill=color)

    def oval(self, x,y,r, fill, edge=None, width=1):
        self.d.ellipse(tuple(round(a*S) for a in (x-r,y-r,x+r,y+r)),fill=fill,outline=edge,width=max(1,round(width*S)))

def polar(x,y,r,angle):
    a = math.radians(angle)
    return x+r*math.sin(a), y-r*math.cos(a)

def tonneau(inset):
    # A gently pinned top and bottom with pronounced, bowed case flanks.
    pts=[]
    for i in range(360):
        a=math.radians(i)
        c,s=math.cos(a),math.sin(a)
        x=math.copysign(abs(c)**0.57,c)
        y=math.copysign(abs(s)**0.57,s)
        pts.append((180+(171-inset)*x*(1-.115*y*y),220+(211-inset)*y))
    return pts

def screw(p,x,y,r):
    p.oval(x,y,r,"#080a0c","#62676b")
    p.oval(x-.4,y-.5,r*.72,"#686e70","#abaeb0")
    p.line([(x-r*.52,y+r*.24),(x+r*.52,y-r*.24)],"#191d20",1.5)

def wheel(size,teeth,spokes):
    im=surface(size,size); p=Pen(im); c=size/2; radius=c-2
    pts=[]
    for i in range(teeth):
        for j,rad in [(0,.91),(.16,1),(.57,1),(.73,.91)]:
            pts.append(polar(c,c,radius*rad,(i+j)*360/teeth))
    p.poly(pts,BRASS)
    p.oval(c,c,radius*.82,(0,0,0,0),GOLD,1.5)
    for i in range(spokes):
        a=i*360/spokes
        p.line([polar(c,c,radius*.13,a-12),polar(c,c,radius*.84,a+8)],GOLD,2.7)
    p.oval(c,c,4.5,"#352527",GOLD)
    p.oval(c,c,2,"#ac4550")
    return im

def hand(size,longhand):
    im=surface(size,size);p=Pen(im); c=size/2; tip=5; w=3.7 if longhand else 5.4
    p.poly([(c,tip),(c+w,c-9),(c+2,c+12),(c-2,c+12),(c-w,c-9)],"#0b1013")
    p.poly([(c,tip+2),(c+w-1,c-10),(c,c-1),(c-w+1,c-10)],"#f5ece0")
    p.line([(c,tip+8),(c,c-14)],"#a8b9bb" if longhand else GOLD,1.7)
    return im

def layers():
    im=surface(360,440,"#06080a");p=Pen(im)
    for inset,color in [(0,"#414b52"),(1,"#a6aba9"),(2,"#282d32"),(5,"#151a1d"),(9,"#626668"),(10,"#a5805e"),(12,"#48382d"),(14,"#13181c"),(18,"#464a4a"),(19,"#101519")]:
        p.poly(tonneau(inset),color)
    for y in range(55,385,4):
        w=114+round(26*math.sin(math.pi*(y-55)/330))
        p.line([(180-w,y),(180+w,y-5)],"#1e2428" if y%3 else "#262c2f",.5)
    for x,y,r in [(127,170,45),(232,172,37),(180,299,64),(167,124,31)]:
        p.oval(x,y,r,"#0a0d10","#7a7061",1.4)
        p.oval(x,y,r-3,"#171a1c","#45433d",1)
        p.oval(x,y,r-7,"#0b0f12","#373733")
    for a,b in [((73,130),(157,207)),((295,125),(202,206)),((77,318),(143,222)),((279,319),(212,228))]:
        p.line([a,b],"#060708",12);p.line([a,b],"#636b70",7);p.line([a,b],"#30373b",4)
        for x,y in [a,b]: screw(p,x,y,3.3)
    for i in range(60):
        a=math.radians(i*6); major=i%5==0
        def indexpoint(d):
            return 180+(144-d)*math.sin(a),219-(170-d)*math.cos(a)
        p.line([indexpoint(0),indexpoint(11 if major else 4)],"#e2d4bd" if major else "#859196",3.7 if major else 1)
    for x,y in [(50,49),(310,49),(30,146),(330,146),(30,293),(330,293),(53,389),(307,389)]:
        screw(p,x,y,5.5)
    # Twin fixed bearing plates and a ruby at twelve o'clock.
    for y in [99,105]:
        p.line([(137,y+7),(158,y),(202,y),(223,y+7)],"#a78060",2)
    p.oval(180,102,4,"#923248","#dfb5a6")
    for x,y in [(136,264),(224,334),(137,334),(224,264)]:
        screw(p,x,y,3)
    bal=wheel(102,24,4); bp=Pen(bal)
    spiral=[polar(51,51,4+i*.075,i*2.7) for i in range(360)]
    bp.line(spiral,"#aab9c8",.8)
    cage=surface(116,116);cp=Pen(cage)
    cp.oval(58,58,55,None,"#c59b68",1.8)
    for i in range(3):
        a=i*120+15
        bridge=[polar(58,58,r,a+deg) for r,deg in [(5,-38),(26,-10),(53,5),(53,14),(24,1),(5,35)]]
        cp.poly(bridge,"#aeb6b9");cp.line(bridge[:3],"#f7f1dc",1)
        screw(cp,*polar(58,58,50,a+9),2.8)
    cp.oval(58,58,6,"#514236",GOLD);cp.oval(58,58,3,"#bc4656")
    cap=surface(18,18); screw(Pen(cap),9,9,7)
    return {"plate":im,"cage":cage,"balance":bal,"train":wheel(80,28,5),"hour":hand(176,False),"minute":hand(236,True),"cap":cap}

def render(art, elapsed):
    im=art["plate"].copy(); seconds=36630+elapsed; turn=seconds%60*6
    def draw(key,x,y,size,angle):
        layer=art[key]
        if layer.width!=size*S: layer=layer.resize((size*S,size*S),Image.Resampling.LANCZOS)
        if angle: layer=layer.rotate(-angle,Image.Resampling.BICUBIC)
        im.alpha_composite(layer,(int((x-size/2)*S),int((y-size/2)*S)))
    draw("train",127,170,80,-turn*2);draw("train",232,172,62,turn*3)
    draw("balance",180,299,102,turn+48*math.sin(2*math.pi*3*seconds))
    draw("cage",180,299,116,turn);draw("hour",180,213,176,seconds/120)
    draw("minute",180,213,236,seconds/10);draw("cap",180,213,18,0)
    return im.convert("RGB").resize((368,448),Image.Resampling.LANCZOS)

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--video",type=Path)
    args=parser.parse_args()
    art=layers();OUT.mkdir(exist_ok=True)
    for name,layer in art.items(): layer.save(OUT/(name+".png"))
    if args.video:
        args.video.parent.mkdir(exist_ok=True,parents=True)
        cmd=["ffmpeg","-v","error","-y","-f","rawvideo","-pix_fmt","rgb24","-s","368x448","-r","60","-i","-","-an","-c:v","libx264","-crf","17","-pix_fmt","yuv420p","-movflags","+faststart",str(args.video)]
        with subprocess.Popen(cmd,stdin=subprocess.PIPE) as proc:
            for i in range(360): proc.stdin.write(render(art,i/60).tobytes())
            proc.stdin.close()
            if proc.wait(): raise SystemExit("Video encoding failed")
        render(art,0).save(args.video.with_suffix(".png"))

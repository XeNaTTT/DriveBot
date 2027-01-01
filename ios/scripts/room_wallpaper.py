"""Generate seamless palm-print wall coverings for the Godot rooms."""
import math
import random
from pathlib import Path
from PIL import Image, ImageDraw

out = Path(__file__).resolve().parents[2]/"godot/data/room"
for name, colors in [
    ("lagoon",["#183236","#335749","#587052","#24493e","#96664b"]),
    ("rose",["#b77a78","#cc9187","#dcaaa0","#a76766","#854849"])]:
    rng=random.Random(33)
    tile=Image.new("RGB",(1024,1024),colors[0])
    draw=ImageDraw.Draw(tile)
    for i in range(18):
        x,y=rng.randrange(1024),rng.randrange(1024)
        tilt=rng.uniform(-1.35,1.35)
        size=rng.uniform(180,460)
        c=rng.choice(colors[1:4])
        for a in [-1024,0,1024]:
            for b in [-1024,0,1024]:
                def point(t,w=0):
                    f=size*(0.2*math.sin(math.pi*t)+w)
                    return (x+a+math.sin(tilt)*size*t+math.cos(tilt)*f,
                            y+b-math.cos(tilt)*size*t+math.sin(tilt)*f)
                for j in range(14):
                    t=j/18
                    for sign in (-1,1):
                        r=0.15*sign*math.sin((t+0.12)*3.3)
                        draw.polygon([point(t),point(t+0.05,r*0.68),point(t+0.16,r),
                            point(t+0.24,r*0.93),point(t+0.12,r*0.45),point(t+0.035)],c)
                draw.line([point(k/30) for k in range(31)],colors[2],width=3)
    tile.resize((512,512), Image.Resampling.LANCZOS).save(out/(name+".png"))

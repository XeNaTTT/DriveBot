"""Generate repeatable furnishing albedo, tangent normals and roughness."""
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont

out = Path(__file__).resolve().parents[2]/"godot/data/room"
out.mkdir(exist_ok=True)
rng = np.random.default_rng(126)
y,x = np.indices((512,512))*np.pi/256

def noise(a,b):
    f = np.fft.fftfreq(512)*512
    window = np.exp(-((f[None,:]/a)**2+(f[:,None]/b)**2))
    n = np.fft.ifft2(np.fft.fft2(rng.normal(size=x.shape))*window).real
    return n/n.std()

def write(name, a):
    Image.fromarray(np.clip(a,0,255).astype("uint8")).save(out/(name+".png"))

def finish(name, shade, height, roughness):
    write(name, shade[:,:,None]*np.array([1.0,0.985,0.96]))
    dx,dy = [(np.roll(height,1,k)-np.roll(height,-1,k))*0.5 for k in (1,0)]
    n = np.stack((dx,-dy,np.ones_like(dx)),axis=-1)
    write(name+"_normal",127.5+127.5*n/np.linalg.norm(n,axis=-1,keepdims=True))
    write(name+"_rough",roughness)

warp = noise(3,5)*1.25+noise(7,15)*0.13
rings = (0.5+0.5*np.cos(23*y+warp))**6
fibers = noise(11,170)
pores = np.maximum(0,noise(42,160)-1.3)
finish("oak",205+noise(3,28)*13+fibers*10-rings*37-pores*35,
       fibers*0.17-rings*0.42-pores*0.5,124+35*rings+pores*40+fibers*11)
u,v = x*32+noise(9,8)*0.07,y*32+noise(8,9)*0.07
thread = np.cos(u)*np.cos(v)
weave = np.cos(2*u)*(1+thread)+np.cos(2*v)*(1-thread)
lint = noise(200,190)
finish("linen",202+weave*15+lint*14+noise(9,9)*8,0.38*weave+lint*0.22,218+weave*8+lint*10)
font = ImageFont.truetype("DejaVuSerif-Bold.ttf",31)
for i,(title,color) in enumerate(zip(["COAST","ATLAS","NOVA","PALMS","OCEAN","SUNSET"],
        ["#743928","#244249","#4a3444","#455b43","#283954","#94432c"])):
    base=np.array(Image.new("RGB",(1,1),color))[0,0]
    rgb=base*(1+0.075*noise(140,180)[:512,:112,None])
    book=Image.fromarray(np.clip(rgb,0,255).astype("uint8"))
    d=ImageDraw.Draw(book)
    for k in [12,22,93,401,485,496]:
        d.rectangle((6,k,105,k+3),fill="#d7ae69")
    d.polygon([(56,37),(77,57),(56,77),(35,57)],outline="#e4bd7a",width=3)
    d.text((56,445),str(i+1).zfill(2),font=font,anchor="mm",fill="#e4bd7a")
    titlebar=Image.new("L",(300,100))
    ImageDraw.Draw(titlebar).text((150,50)," ".join(title),font=font,anchor="mm",fill=255)
    book.paste("#ffe7b0",(6,97,106,397),titlebar.transpose(Image.Transpose.ROTATE_270))
    book.save(out/f"volume{i}.png")

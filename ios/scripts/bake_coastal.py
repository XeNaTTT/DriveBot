"""Offline palette to PBR pass. Requires Pillow and usd-core. Run after Sculta export."""
import io
import math
from math import sin
import random
import shutil
import tempfile
import zipfile
from functools import lru_cache
from pathlib import Path
from PIL import Image, ImageChops
from pxr import Sdf, Usd, UsdGeom, UsdShade, UsdUtils

ROOT = Path(__file__).resolve().parents[1] / "Runner" / "RallyAssets"
TILE = 64
MAPS = ("palette", "roughness", "metallic", "normal")


# Keep the Sculta IDs as material keys. Several meshes (including fragments)
# share the same paint, and the original ID also seeds the surface variation.
STREET_FINISHES = {
    # Limewash, blue-grey glazing, aged metal and brass.
    "fff0cf":"f5efdf", "164259":"334e5b", "3b8797":"577780",
    "233247":"273237", "55dcca":"467575", "c4dfdf":"afb5af",
    "ffbc53":"c5a26c", "447e96":"637f87", "c4e7e2":"c5d5cf",
    # Ocean, Downtown, Palm, Motor, Market and Cinema.
    "ff9285":"e3b2a1", "00a99b":"38646a", "226080":"acc2c1",
    "75eedb":"f2e6cf", "ffe4ae":"e9d8b6", "b34e42":"964433",
    "51858c":"9eafa5", "ffae36":"bb6b49", "ffa35a":"efcda6",
    "df4860":"aa3931", "833c79":"ce9484", "ff648b":"883c37",
    "499852":"607a40", "2a9d8e":"436c53", "278d87":"416456",
    # Motor works, bike shop, patrol, air and rocket storefronts.
    "17a79c":"82aaa0", "f57874":"ba5141", "336999":"426177",
    "e9d8b6":"e5d2b6", "38314f":"465157", "ffd7a1":"f1ddba",
    "fe644a":"aa4637", "ff7142":"c28045", "f93958":"b84739",
}
VEHICLE_FINISHES = {
    "13aaa6":"33837d", "ffd265":"e6c187", "ed6451":"bc493c",
    "19bda5":"387365", "6094eb":"52769b", "ffae26":"d99334",
    "637459":"616f50", "f93958":"bf2723", "164259":"293e4b",
    "132840":"22323c", "c4dfdf":"b8c2c2", "547b99":"59707a",
    "fff0cf":"efe8d7", "efb664":"c69a62",
}


@lru_cache(maxsize=128)
def swatch(rgb, vehicle, coastal=True):
    key = bytes(rgb).hex()
    palette = VEHICLE_FINISHES if vehicle else STREET_FINISHES
    r,g,b = bytes.fromhex(palette.get(key,key)) if coastal else rgb
    rng = random.Random(bytes(rgb))
    pane = rgb in [(22,66,89),(19,40,64),(59,135,151)]
    steel = rgb in [(196,223,223),(84,123,153)]
    rubber = max(rgb) < 80 and not pane
    gloss = 46 if pane else 84 if steel else 181 if rubber else 81 if vehicle else 161
    metal = 190 if steel else 0 if rubber or pane else 64 if vehicle else 4
    if coastal:
        if pane:
            gloss = 60
        elif steel:
            gloss,metal = 83,185
        elif not rubber:
            gloss = 72 if vehicle else 197
    planes = [Image.new(mode,(TILE,TILE)) for mode in ("RGB","L","L","L")]
    def noise(n):
        return Image.frombytes("L",(n,n),rng.randbytes(n*n)).resize((TILE,TILE),Image.Resampling.BICUBIC)
    grime, freckles, oil = noise(6),noise(31),noise(4)
    scars = Image.new("L",(TILE,TILE))
    for _ in range((9 if vehicle else 3) if coastal else (22 if vehicle else 11)):
        x,y = rng.randrange(TILE),rng.randrange(TILE)
        length,dy,value = rng.randint(2,17),rng.randint(-4,3),rng.randint(34,160)
        for step in range(min(length,TILE-x)):
            row = y + round(step*dy/length)
            if 0 <= row < TILE: scars.putpixel((x+step,row),value)
    for y in range(TILE):
        for x in range(TILE):
            p = (x,y)
            edge = max(0,1-min(x,y,63-x,63-y)/11)
            dust = edge*(0.14+grime.getpixel(p)/370) + (y/63)**5*0.17
            chip = edge > (.68 if coastal else .38) and freckles.getpixel(p)>175 and not pane
            smear = max(0,oil.getpixel(p)-166)/100
            scratch = scars.getpixel(p)/255
            grit = (freckles.getpixel(p)-128)/128
            if coastal: dust *= .55
            shade = 1.04 + grit*.041 - dust*.29 - smear*.14 + scratch*.32
            if pane:
                shade += (1-y/63)*.38 + .18*math.exp(-((y+.34*x-28)/4)**2)
            color = (119,110,98) if chip else (r*shade+dust*22,g*shade+dust*15,b*shade+dust*7)
            planes[0].putpixel(p,tuple(min(255,max(0,round(v))) for v in color))
            planes[1].putpixel(p,int(gloss+dust*60+scratch*46-smear*31+grit*6))
            planes[2].putpixel(p, (161 if vehicle else 0) if chip else int(metal*(1-dust*.6)))
            planes[3].putpixel(p,int(132+grit*(2 if pane else 7)-scratch*38-22*chip+edge*6))
    h = planes[3]
    def slope(x,y):
        return ImageChops.subtract(ImageChops.offset(h,x,y),ImageChops.offset(h,-x,-y),.65,128)
    planes[3] = Image.merge("RGB",(slope(1,0),slope(0,-1),Image.new("L",h.size,253)))
    return planes


def unwrap(mesh, colors, side):
    # Split by connected face island. The original exporter splits hard edges.
    points = mesh.GetPointsAttr().Get()
    faces = mesh.GetFaceVertexIndicesAttr().Get()
    st = UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st")
    uv = st.Get()
    assert len(uv)==len(points)
    parent = list(range(len(points)))
    def find(i):
        while parent[i]!=i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for i in range(0,len(faces),3):
        a,b,c = faces[i:i+3]
        parent[find(b)] = find(a)
        parent[find(c)] = find(a)
    groups = {}
    for i in range(len(points)):
        groups.setdefault(find(i),[]).append(i)
    for indices in groups.values():
        lo = [min(points[i][j] for i in indices) for j in range(3)]
        span = [max(points[i][j] for i in indices)-lo[j] for j in range(3)]
        a,b = sorted(range(3),key=span.__getitem__,reverse=True)[:2]
        if a==1: a,b = b,a
        for i in indices:
            tile = colors[tuple(uv[i])]
            u,v = [(points[i][j]-lo[j])/max(span[j],1e-8) for j in (a,b)]
            uv[i] = ((tile%side+(5+54*u)/64)/side,1-(tile//side+(5+54*(1-v))/64)/side)
    st.Set(uv)


def workshop(images, colors, side):
    # Larger atlas only for the close-up garage. No extra textures on AR models.
    size = 256
    maps = [im.resize((side*size,)*2,Image.Resampling.BICUBIC) for im in images]
    emission = Image.new("RGB",maps[0].size)
    for i,rgb in enumerate(colors):
        x0,y0 = i%side*size,i//side*size
        if rgb in [(100,250,255),(255,183,72)]:
            emission.paste(rgb,(x0,y0,x0+size,y0+size))
        if rgb not in [(251,200,145),(101,53,53),(38,39,56)]: continue
        for y in range(size):
            for x in range(size):
                p = (x0+x,y0+y)
                u,v = (x-20)/216,(y-20)/216
                if rgb==(251,200,145):
                    # Planet limb, warm star and high-altitude haze outside the glazing.
                    d = math.hypot((u-.34)*2.76,v-.61)
                    horizon = v-.72-1.6*(u-.48)**2
                    air = math.exp(-abs(horizon)*15)
                    sun = min(1.0,math.exp(-d*6)+max(0,1-(d-.064)*180))
                    stars = 150 if (x*361+y*701+x*y)%523==0 and horizon<0 else 0
                    sky = (17+v*130,23+v*35,65+v*33) if horizon<0 else (7,23,39)
                    c = tuple(min(255,int(a+sun*b+air*f+stars)) for a,b,f in zip(sky,(365,232,114),(174,102,54)))
                    emission.putpixel(p,c)
                    maps[0].putpixel(p,(4,5,8))
                else:
                    a,b = (u+v)*math.pi*5,(u-v)*math.pi*5
                    if rgb==(38,39,56): a,b = a*4,b*4
                    seam = min(abs(sin(a)),abs(sin(b)))
                    stitch = seam < .09 and int((u+2*v)*82)%3==0
                    tint = 1.65 if stitch else .48+.61*min(1,seam*3)
                    maps[0].putpixel(p,tuple(int(tint*n) for n in maps[0].getpixel(p)))
                    maps[3].putpixel(p,(int(128+32*sin(2*a)),int(128+32*sin(2*b)),249))
    return maps+[emission]


def bake(path):
    with zipfile.ZipFile(path) as archive:
        if '0/normal.png' in archive.namelist(): return
        palette = Image.open(io.BytesIO(archive.read("0/palette.png"))).convert("RGB")
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        stage = Usd.Stage.Open(str(path))
        src = folder/"model.usdc"
        stage.GetRootLayer().Export(str(src))
        stage = Usd.Stage.Open(str(src))
        meshes = [UsdGeom.Mesh(p) for p in stage.Traverse() if p.IsA(UsdGeom.Mesh)]
        coords = sorted({tuple(v) for m in meshes for v in UsdGeom.PrimvarsAPI(m).GetPrimvar("st").Get()})
        colors = {xy:i for i,xy in enumerate(coords)}
        side = 4 if len(colors)<=16 else 8
        assert len(colors)<=side*side
        images = [Image.new(mode,(side*TILE,)*2) for mode in ("RGB","L","L","RGB")]
        swatches = []
        for (u,v),i in colors.items():
            rgb = palette.getpixel((int(u*palette.width),int((1-v)*palette.height)))
            swatches.append(rgb)
            for out,tile in zip(images,swatch(rgb,path.name.startswith(("Car","Street")),path.stem!="CoastalBay")):
                out.paste(tile,(i%side*TILE,i//side*TILE))
        for mesh in meshes: unwrap(mesh,colors,side)
        t = Sdf.ValueTypeNames
        surface = UsdShade.Shader.Get(stage,"/Model/Paint/Surface")
        reader = UsdShade.Shader.Get(stage,"/Model/Paint/UV")
        if path.stem=="CoastalBay": images = workshop(images,swatches,side)
        for name,image in zip(MAPS+("emission",),images):
            image.save(folder/(name+".png"))
            if name=="palette":
                UsdShade.Shader.Get(stage,"/Model/Paint/Palette").GetInput("file").Set(Sdf.AssetPath("palette.png"))
                continue
            tex = UsdShade.Shader.Define(stage,"/Model/Paint/"+name)
            tex.CreateIdAttr("UsdUVTexture")
            tex.CreateInput("file",t.Asset).Set(Sdf.AssetPath(name+".png"))
            tex.CreateInput("sourceColorSpace",t.Token).Set("raw")
            tex.CreateInput("st",t.Float2).ConnectToSource(reader.GetOutput("result"))
            if name=="emission":
                tex.GetInput("sourceColorSpace").Set("sRGB")
                surface.CreateInput("emissiveColor",t.Color3f).ConnectToSource(tex.CreateOutput("rgb",t.Float3))
            elif name=="normal":
                tex.CreateInput("scale",t.Float4).Set((2,2,2,1))
                tex.CreateInput("bias",t.Float4).Set((-1,-1,-1,0))
                surface.CreateInput(name,t.Normal3f).ConnectToSource(tex.CreateOutput("rgb",t.Float3))
            else:
                surface.GetInput(name).ConnectToSource(tex.CreateOutput("r",t.Float))
        stage.GetRootLayer().Save()
        output = folder/"finished.usdz"
        assert UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(src)),str(output))
        with zipfile.ZipFile(output) as package:
            assert all("0/"+name+".png" in package.namelist() for name in MAPS)
        shutil.copyfile(output,path)
        print(path.name,flush=True)


if __name__=="__main__":
    for pattern in ("Car_*","Street_*","Shop*","House_*"):
        for asset in sorted(ROOT.glob(pattern+".usdz")):
            bake(asset)

"""Run with Python + Pillow before build.py. Generates the two packed, embedded color maps."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ROWS = [
    [('ESC',1)]+[(s,1) for s in '1 2 3 4 5 6 7 8 9 0 - ='.split()]+[('BACK',2),('DEL',1)],
    [('TAB',1.5)]+[(s,1) for s in 'Q W E R T Y U I O P [ ]'.split()]+[(chr(92),1.5),('HOME',1)],
    [('CAPS',1.75)]+[(s,1) for s in ['A','S','D','F','G','H','J','K','L',';',chr(39)]]+[('ENTER',2.25),('PG UP',1)],
    [('SHIFT',2.25)]+[(s,1) for s in 'Z X C V B N M , . /'.split()]+[('SHIFT',1.75),('UP',1),('PG DN',1)],
    [('CTRL',1.25),('WIN',1.25),('ALT',1.25),('SPACE',6.25),('ALT',1),('FN',1),('CTRL',1),('LEFT',1),('DOWN',1),('RIGHT',1)],
]
KEYS = [label for row in ROWS for label,width in row]

def make():
    from PIL import Image, ImageDraw, ImageFont
    out = ROOT / 'textures'
    out.mkdir(exist_ok=True)
    def font(size, bold=False, mono=False):
        names = ['C:/Windows/Fonts/consolab.ttf' if bold else 'C:/Windows/Fonts/consola.ttf','DejaVuSansMono.ttf'] if mono else ['C:/Windows/Fonts/segoeuib.ttf' if bold else 'C:/Windows/Fonts/segoeui.ttf','DejaVuSans.ttf']
        for name in names:
            try: return ImageFont.truetype(name,size)
            except OSError: continue
        return ImageFont.load_default(size=size)
    atlas = Image.new('RGB',(1024,512),'#242e36')
    d = ImageDraw.Draw(atlas)
    mod = {'TAB','CAPS','SHIFT','CTRL','ALT','WIN','FN','BACK','HOME','DEL','PG UP','PG DN','UP','LEFT','DOWN','RIGHT'}
    for i,label in enumerate(KEYS):
        x,y=(i%12)*84,(i//12)*84
        hot=label in {'ESC','ENTER'}
        bg=('#de9b4d' if hot else '#4b5c64' if label in mod else '#323c43')
        ink=('#2a211b' if hot else '#e6f1e9')
        d.rectangle([x,y,x+83,y+83],fill=bg)
        if label=='SPACE': continue
        if label in {'UP','DOWN','LEFT','RIGHT'}:
            cx,cy=x+42,y+42
            pts=[(-12,5),(0,-8),(12,5)]
            for _ in range(['UP','RIGHT','DOWN','LEFT'].index(label)): pts=[(-b,a) for a,b in pts]
            d.line([(cx+a,cy+b) for a,b in pts],fill=ink,width=4)
        else:
            d.text((x+12,y+12),label,font=font(30 if len(label)==1 else 17,True,True),fill=ink)
            if 1 <= i <= 12: d.text((x+60,y+56),['!','@','#','$','%','^','&','*','(',')','_','+'][i-1],font=font(15,False,True),fill=ink)
            if label in ('F','J'): d.rounded_rectangle((x+30,y+64,x+55,y+67),radius=1,fill='#869297')
    atlas.save(out/'key-legends.png',optimize=True)
    im=Image.new('RGB',(1280,720),'#14232c'); d=ImageDraw.Draw(im)
    def text(x,y,s,size,color='#d8e6e5',bold=False,mono=False): d.text((x,y),s,font=font(size,bold,mono),fill=color)
    d.rectangle((0,0,1280,69),fill='#20343f'); d.rectangle((0,67,1280,69),fill='#4a6a71')
    for i,height in enumerate((14,24,35)): d.rectangle((45+11*i,50-height,51+11*i,50),fill='#65cac0')
    text(93,15,'NORTH  /  SYSTEM FIRMWARE',27,bold=True); text(1027,24,'UEFI   •   BENCH',18,'#91b7bc',mono=True)
    text(52,105,'BOOT DIAGNOSTICS',17,'#75cdc0',True,True); text(49,130,'Power-on self-test',57,bold=True)
    text(52,214,'Platform status before operating system handoff',25,'#93adb5')
    d.rectangle((52,282,1228,284),fill='#42616a')
    items=[('01','PROCESSOR','AMD Ryzen 7 7700X','READY'),('02','MEMORY','DDR5 training','PASS'),('03','GRAPHICS','Display output active','PASS'),('04','BOOT DEVICE','USB installation media','DETECTED')]
    for j,(n,label,value,status) in enumerate(items):
        y=301+j*74; text(52,y+9,n,18,'#6f929e',mono=True); text(117,y+7,label,22,'#9ab6bc',True,True); text(413,y+2,value,29,bold=True)
        d.ellipse((1032,y+20,1042,y+30),fill='#70d5ae'); text(1064,y+9,status,20,'#91debd',True,True);d.rectangle((52,y+60,1228,y+61),fill='#304851')
    d.rectangle((0,641,1280,720),fill='#1b303b');text(53,666,'F2   Setup',21,'#c5dddb',True,True);text(304,666,'F11   Boot menu',21,'#c5dddb',True,True);text(955,666,'POST COMPLETE',20,'#78d5b3',True,True)
    im.save(out/'post-display.png',optimize=True)

if __name__ == '__main__':
    make()

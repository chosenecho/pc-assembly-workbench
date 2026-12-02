from pathlib import Path
import sys
from PIL import Image,ImageDraw,ImageFont
base=Path(__file__).resolve().parent;src=Path(sys.argv[1]); im=Image.new('RGB',(1556,1070),'#111d24');d=ImageDraw.Draw(im)
def font(size,bold=False,mono=False):
    names=['C:/Windows/Fonts/consola.ttf','DejaVuSansMono.ttf'] if mono else ['C:/Windows/Fonts/segoeuib.ttf' if bold else 'C:/Windows/Fonts/segoeui.ttf','DejaVuSans.ttf']
    for name in names:
        try:return ImageFont.truetype(name,size)
        except OSError:continue
    return ImageFont.load_default(size=size)
d.text((40,26),'POST workbench',font=font(50,True),fill='#eaf3ed');d.text((43,100),'Fractal North  /  Ryzen 7 7700X',font=font(23,False,True),fill='#91b3b2')
tiles=[('service-glove-l','Left service glove','15 joint pivots'),('service-glove-r','Right service glove','15 joint pivots'),('post-monitor-24','POST display','23.8-inch panel'),('post-monitor-stand','Desktop stand','100 mm VESA'),('bench-keyboard-65','65% keyboard','19.05 mm pitch'),('bench-optical-mouse','Optical mouse','Split primary buttons'),('hdmi-a-bench-cable','HDMI cable','Type-A / Type-A'),('usb-install-media','Installation media','USB Type-A')]
for i,(slug,title,detail) in enumerate(tiles):
    x=36+(i%4)*374;y=165+(i//4)*428;w,h=362,408;d.rounded_rectangle((x,y,x+w,y+h),radius=9,fill='#203039');d.rounded_rectangle((x+2,y+2,x+w-2,y+288),radius=8,fill='#354b55')
    tile=Image.open(src/(slug+'.png')).convert('RGBA');tile.thumbnail((w-10,282),Image.Resampling.LANCZOS);im.paste(tile,(x+(w-tile.width)//2,y+(289-tile.height)//2),tile)
    d.text((x+16,y+305),title,font=font(28,True),fill='#e9f0eb');d.text((x+17,y+355),detail,font=font(18,False,True),fill='#a8c7bf')
im.save(base/'preview.png',optimize=True)

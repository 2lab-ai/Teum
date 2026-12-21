from pathlib import Path
from PIL import Image
import math
im=Image.open('ios/App/Assets.xcassets/AppIcon.appiconset/Icon-1024.png').convert('L')
def px(deg,r):
 a=math.radians(deg-90); return im.getpixel((round(512+r*math.cos(a)),round(512+r*math.sin(a))))
# Cardinal hands reach almost to the ring, while the 6->9 open arc stays empty.
for d in (0,90,180,270): assert px(d,360)<80,(d,px(d,360))
for d in (195,210,225,240,255): assert px(d,300)>220,(d,px(d,300))
# Three remaining quadrants carry 2lab.ai-style spokes.
for d in (30,60,120,150,300,330): assert px(d,300)<80,(d,px(d,300))
print('Teum icon geometry passed')

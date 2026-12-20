"""Builds the launcher icon's foreground from tool/icon/source.jpg (gil's icon).

The ring of the icon is about 1610 px across in the 2048 px source. It is
placed so the ring spans 64 dp of the 108 dp adaptive layer: inside the 66 dp
that every launcher shape keeps, so no mask clips it. The rest is the icon's
own black, the same as the background layer.
"""
from pathlib import Path
from PIL import Image

root = Path(__file__).resolve().parents[2]
src = Image.open(root / 'tool/icon/source.jpg').convert('RGB')
ring = 1610.0
side = round(108 / 64 * ring)  # source pixels for the full 108 dp
canvas = Image.new('RGB', (side, side), (0, 0, 0))
canvas.paste(src, ((side - src.width) // 2, (side - src.height) // 2))
res = root / 'android/app/src/main/res'
for name, px in {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}.items():
    d = res / f'mipmap-{name}'
    d.mkdir(exist_ok=True)
    canvas.resize((px, px), Image.LANCZOS).save(d / 'ic_launcher_foreground.png', optimize=True)
print('side', side)

"""Draws made-up pictures for the screenshot harness (no real photos)."""
import math, os, random, sys
from PIL import Image, ImageDraw, ImageFilter

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
W, H = 600, 600
random.seed(7)

def grad(top, bottom, w=W, h=H):
    im = Image.new('RGB', (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        t = y / h
        d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)))
    return im

def sea(i):
    im = grad((120, 190, 245), (190, 230, 255))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 330, W, 470], fill=(30, 120 + i * 10, 190))
    for k in range(6):
        y = 345 + k * 20
        d.arc([k * 60 - 40, y, k * 60 + 120, y + 30], 200, 340, fill=(220, 240, 255), width=3)
    d.rectangle([0, 470, W, H], fill=(236, 214, 160))
    d.ellipse([430 - i * 40, 70, 520 - i * 40, 160], fill=(255, 230, 120))
    return im

def sunset(i):
    im = grad((255, 140 + i * 10, 90), (120, 60, 140))
    d = ImageDraw.Draw(im)
    d.ellipse([220, 260, 380, 420], fill=(255, 210, 120))
    d.rectangle([0, 360, W, H], fill=(60, 40, 90))
    d.polygon([(0, 360), (150, 250), (320, 360)], fill=(80, 50, 100))
    return im

def hills(i):
    im = grad((170, 215, 250), (230, 245, 255))
    d = ImageDraw.Draw(im)
    d.polygon([(0, 420), (180, 220), (380, 420)], fill=(110, 140, 170))
    d.polygon([(200, 420), (420, 180), (650, 420)], fill=(90, 120, 150))
    d.polygon([(380, 205), (420, 180), (455, 210)], fill=(250, 250, 255))
    d.rectangle([0, 420, W, H], fill=(90 + i * 10, 160, 90))
    for k in range(9):
        x = 20 + k * 68
        d.polygon([(x, 470), (x + 20, 410), (x + 40, 470)], fill=(40, 110, 60))
    return im

def cake(i):
    im = grad((250, 232, 240), (240, 210, 225))
    d = ImageDraw.Draw(im)
    d.ellipse([110, 420, 490, 500], fill=(255, 255, 255))
    d.rectangle([160, 290, 440, 450], fill=(160, 90, 60))
    d.ellipse([160, 260, 440, 320], fill=(250, 200, 220))
    d.rectangle([160, 290, 440, 320], fill=(250, 200, 220))
    for k in range(4):
        x = 200 + k * 65
        d.rectangle([x, 200, x + 12, 270], fill=[(120, 180, 255), (255, 200, 80), (150, 220, 140), (240, 120, 160)][k])
        d.ellipse([x - 4, 175, x + 16, 205], fill=(255, 190, 60))
    return im

def flowers(i):
    im = grad((215, 240, 205), (160, 210, 150))
    d = ImageDraw.Draw(im)
    for k in range(7):
        cx, cy = 80 + k * 75, 260 + (k % 3) * 90
        d.line([(cx, cy), (cx, 600)], fill=(60, 130, 60), width=5)
        col = [(255, 120, 150), (255, 200, 70), (180, 120, 255)][k % 3]
        for a in range(6):
            r = math.radians(a * 60 + 30)
            d.ellipse([cx + 28 * math.cos(r) - 20, cy + 28 * math.sin(r) - 20, cx + 28 * math.cos(r) + 20, cy + 28 * math.sin(r) + 20], fill=col)
        d.ellipse([cx - 14, cy - 14, cx + 14, cy + 14], fill=(255, 235, 120))
    return im

def city(i):
    im = grad((40, 50, 90), (240, 150, 110))
    d = ImageDraw.Draw(im)
    for k in range(8):
        x = k * 78
        h = 200 + (k * 53) % 220
        d.rectangle([x, H - h, x + 66, H], fill=(30 + k * 5, 35, 60))
        for wy in range(H - h + 20, H - 20, 34):
            for wx in (x + 10, x + 38):
                if random.random() < 0.6:
                    d.rectangle([wx, wy, wx + 16, wy + 18], fill=(255, 220, 140))
    return im

def kid(i, hair, shirt, bg):
    im = grad(bg, tuple(max(0, c - 40) for c in bg))
    d = ImageDraw.Draw(im)
    d.ellipse([120, 470, 480, 760], fill=shirt)
    d.ellipse([170, 110, 430, 400], fill=hair)
    d.ellipse([190, 160, 410, 420], fill=(250, 214, 185))
    d.pieslice([170, 100, 430, 300], 180, 360, fill=hair)
    ex = 248
    d.ellipse([ex - 14, 260, ex + 14, 288], fill=(60, 40, 30))
    d.ellipse([352 - 14, 260, 352 + 14, 288], fill=(60, 40, 30))
    d.arc([250, 300, 350, 370], 20, 160, fill=(200, 80, 90), width=7)
    d.ellipse([215, 305, 245, 325], fill=(250, 170, 170))
    d.ellipse([355, 305, 385, 325], fill=(250, 170, 170))
    if i:
        im = im.rotate(i * 4, fillcolor=bg)
    return im

def chat(i):
    im = Image.new('RGB', (540, 1080), (236, 229, 221))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 540, 110], fill=(0, 128, 105))
    d.ellipse([20, 30, 80, 90], fill=(200, 220, 210))
    d.rounded_rectangle([100, 45, 300, 70], 8, fill=(220, 240, 235))
    y = 150
    for k in range(9):
        mine = k % 2 == 1
        w = 180 + (k * 37) % 200
        x0 = 540 - 30 - w if mine else 30
        d.rounded_rectangle([x0, y, x0 + w, y + 70], 16, fill=(220, 248, 198) if mine else (255, 255, 255))
        for ln in range(2):
            d.rounded_rectangle([x0 + 16, y + 16 + ln * 22, x0 + w - 30 - ln * 40, y + 28 + ln * 22], 5, fill=(200, 200, 200))
        y += 95
    return im

def receipt(i):
    im = grad((90, 80, 70), (60, 55, 50), 600, 800)
    d = ImageDraw.Draw(im)
    d.rectangle([150, 40, 450, 760], fill=(250, 250, 245))
    d.rounded_rectangle([200, 80, 400, 110], 6, fill=(60, 60, 60))
    for k in range(14):
        y = 150 + k * 34
        d.rectangle([180, y, 330, y + 12], fill=(150, 150, 150))
        d.rectangle([370, y, 420, y + 12], fill=(120, 120, 120))
    d.rectangle([180, 660, 420, 690], fill=(40, 40, 40))
    return im

def greeting(i):
    im = grad((255, 236, 180), (255, 190, 120))
    d = ImageDraw.Draw(im)
    for k in range(5):
        cx, cy = 90 + k * 105, 470
        for a in range(5):
            r = math.radians(a * 72)
            d.ellipse([cx + 26 * math.cos(r) - 22, cy + 26 * math.sin(r) - 22, cx + 26 * math.cos(r) + 22, cy + 26 * math.sin(r) + 22], fill=(240, 90, 120))
        d.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], fill=(255, 220, 90))
    d.rounded_rectangle([110, 120, 490, 190], 20, fill=(180, 60, 40))
    d.rounded_rectangle([160, 220, 440, 260], 14, fill=(200, 110, 60))
    return im

def blurry(i):
    return hills(1).filter(ImageFilter.GaussianBlur(14))

def dark(i):
    return Image.eval(city(0), lambda v: v // 6)

pics = [
    ('sea', sea, 0), ('sea', sea, 1), ('sunset', sunset, 0), ('hills', hills, 0), ('cake', cake, 0),
    ('flowers', flowers, 0), ('city', city, 0), ('sunset', sunset, 1), ('hills', hills, 1), ('sea', sea, 2),
]
kids = [((120, 70, 40), (255, 120, 150), (200, 225, 255)), ((40, 30, 25), (80, 150, 240), (255, 230, 200)),
        ((200, 150, 70), (120, 200, 130), (230, 220, 255))]
n = 1
def save(im):
    global n
    im.convert('RGB').save(os.path.join(out, f'{n}.jpg'), quality=85)
    n += 1
for name, f, i in pics:
    save(f(i))               # 1..10
for k, (h, s, b) in enumerate(kids):
    for i in range(3):
        save(kid(i, h, s, b))  # 11..19 (3 kids x 3)
for i in range(3):
    save(chat(i))            # 20..22 screenshots
save(receipt(0)); save(receipt(1))  # 23, 24
save(greeting(0)); save(greeting(1))  # 25, 26
save(blurry(0)); save(dark(0))  # 27, 28
save(sea(0)); save(cake(0))   # 29, 30 duplicates of 1 and 5
print(n - 1)

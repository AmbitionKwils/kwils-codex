from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import math
import random


ROOT = Path("/Users/kwils/Documents/New project")
ASSETS = ROOT / "assets"
ASSETS.mkdir(exist_ok=True)


def font(size, bold=False):
    candidates = [
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
    ]
    for path in candidates:
        if Path(path).exists():
            return ImageFont.truetype(path, size=size, index=0)
    return ImageFont.load_default()


def rounded_rect(draw, xy, radius, fill, outline=None, width=1):
    draw.rounded_rectangle(xy, radius=radius, fill=fill, outline=outline, width=width)


def gradient(size, top, bottom):
    w, h = size
    img = Image.new("RGB", size)
    draw = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        col = tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3))
        draw.line([(0, y), (w, y)], fill=col)
    return img


def hero():
    w, h = 1800, 1120
    img = gradient((w, h), (246, 248, 251), (229, 236, 242)).convert("RGBA")
    draw = ImageDraw.Draw(img)

    # Court plane.
    court = [(150, 610), (1650, 610), (1770, 1030), (30, 1030)]
    draw.polygon(court, fill=(34, 143, 126, 255))
    draw.line([(150, 610), (1650, 610), (1770, 1030), (30, 1030), (150, 610)], fill=(234, 251, 247, 230), width=6)
    for x in [390, 900, 1410]:
        top_x = 150 + (x - 30) * 0.86
        draw.line([(top_x, 610), (x, 1030)], fill=(234, 251, 247, 190), width=4)
    for y in [700, 820, 940]:
        inset = (y - 610) * 0.28
        draw.line([(150 - inset, y), (1650 + inset, y)], fill=(234, 251, 247, 190), width=4)

    # Net.
    draw.line([(70, 730), (1730, 730)], fill=(18, 31, 42, 230), width=5)
    for x in range(90, 1730, 36):
        draw.line([(x, 708), (x + 8, 752)], fill=(18, 31, 42, 72), width=2)

    # Floating product glass.
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle((480, 145, 1320, 595), radius=46, fill=(20, 40, 60, 65))
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    img.alpha_composite(shadow)
    rounded_rect(draw, (455, 115, 1345, 565), 48, (255, 255, 255, 238), (218, 226, 235, 255), 2)
    rounded_rect(draw, (510, 165, 1290, 515), 30, (17, 23, 31, 255))

    # Camera UI.
    draw.text((555, 197), "Kwils Replay", fill=(246, 248, 250), font=font(30))
    draw.text((555, 238), "Court A · 双机位同步", fill=(150, 164, 178), font=font(20))
    draw.ellipse((1165, 190, 1191, 216), fill=(244, 67, 54))
    draw.text((1205, 192), "REC", fill=(244, 247, 250), font=font(22))
    rounded_rect(draw, (555, 292, 900, 462), 24, (39, 159, 139, 255))
    rounded_rect(draw, (930, 292, 1235, 462), 24, (229, 235, 242, 255))
    draw.text((585, 322), "底线视角", fill=(255, 255, 255), font=font(24))
    draw.text((585, 366), "00:18:42", fill=(255, 255, 255), font=font(42))
    draw.text((965, 322), "网前视角", fill=(31, 42, 55), font=font(24))
    draw.text((965, 366), "高光候选 12", fill=(31, 42, 55), font=font(34))
    draw.line((555, 485, 1235, 485), fill=(86, 98, 112), width=5)
    draw.line((555, 485, 815, 485), fill=(74, 222, 188), width=6)

    # Shuttlecock.
    cx, cy = 1385, 635
    for a in range(-55, 56, 22):
        x2 = cx + int(math.cos(math.radians(a - 90)) * 132)
        y2 = cy + int(math.sin(math.radians(a - 90)) * 132)
        draw.line((cx, cy, x2, y2), fill=(245, 248, 252, 220), width=8)
    draw.ellipse((1345, 610, 1425, 690), fill=(255, 255, 255), outline=(202, 211, 219), width=4)
    draw.ellipse((1366, 631, 1404, 669), fill=(31, 42, 55))

    img = img.convert("RGB")
    img.save(ASSETS / "kwils-hero.jpg", quality=92)


def feature_recording():
    w, h = 1400, 900
    img = gradient((w, h), (248, 249, 251), (235, 239, 244)).convert("RGBA")
    draw = ImageDraw.Draw(img)
    rounded_rect(draw, (120, 90, 1280, 810), 54, (255, 255, 255, 255), (224, 230, 238), 2)
    rounded_rect(draw, (180, 160, 1220, 640), 34, (18, 24, 32, 255))
    draw.text((230, 205), "多视角录像", fill=(255, 255, 255), font=font(48))
    draw.text((230, 268), "2 台摄像头 · 同步时间轴 · 本地存储", fill=(154, 168, 182), font=font(28))
    for i, x in enumerate([230, 535, 840]):
        rounded_rect(draw, (x, 350, x + 250, 515), 26, (38 + i * 26, 147 + i * 16, 130 + i * 10, 255))
        draw.text((x + 28, 384), ["底线", "侧方", "网前"][i], fill=(255, 255, 255), font=font(30))
        draw.text((x + 28, 438), ["1080p60", "同步", "回放"][i], fill=(255, 255, 255), font=font(34))
    draw.line((230, 705, 1165, 705), fill=(204, 212, 222), width=8)
    draw.line((230, 705, 730, 705), fill=(16, 185, 129), width=10)
    draw.ellipse((718, 692, 742, 716), fill=(16, 185, 129))
    img.convert("RGB").save(ASSETS / "recording.jpg", quality=92)


def feature_community():
    w, h = 1400, 900
    img = gradient((w, h), (245, 247, 250), (231, 237, 243)).convert("RGBA")
    draw = ImageDraw.Draw(img)
    for i, (x, y, name, level) in enumerate([
        (170, 180, "Kevin", "双打 · 中级"),
        (610, 120, "Wils", "今晚 8 点"),
        (860, 370, "Anna", "缺 1 人"),
        (320, 515, "Coach Li", "训练局"),
    ]):
        rounded_rect(draw, (x, y, x + 370, y + 170), 34, (255, 255, 255, 245), (222, 229, 236), 2)
        color = [(31, 122, 224), (20, 184, 166), (245, 158, 11), (99, 102, 241)][i]
        draw.ellipse((x + 32, y + 42, x + 104, y + 114), fill=color)
        draw.text((x + 128, y + 42), name, fill=(20, 28, 38), font=font(30))
        draw.text((x + 128, y + 86), level, fill=(92, 104, 118), font=font(24))
    draw.line((540, 265, 610, 205), fill=(142, 154, 168), width=4)
    draw.line((790, 250, 860, 430), fill=(142, 154, 168), width=4)
    draw.line((535, 600, 860, 455), fill=(142, 154, 168), width=4)
    draw.text((120, 735), "组队、约球、训练局", fill=(15, 23, 42), font=font(54))
    draw.text((120, 800), "按水平、距离和时间自动匹配球友。", fill=(88, 101, 116), font=font(30))
    img.convert("RGB").save(ASSETS / "community.jpg", quality=92)


def feature_gear():
    w, h = 1400, 900
    img = gradient((w, h), (247, 248, 250), (232, 237, 242)).convert("RGBA")
    draw = ImageDraw.Draw(img)
    draw.text((120, 105), "装备展示与售卖", fill=(15, 23, 42), font=font(58))
    draw.text((120, 178), "球拍、球鞋、手胶、训练设备，一页看懂。", fill=(88, 101, 116), font=font(30))
    for i, (x, title, price, color) in enumerate([
        (120, "Kwils Aero 77", "¥699", (31, 122, 224)),
        (520, "Feather Pro", "¥129", (20, 184, 166)),
        (920, "Court Bag", "¥399", (15, 23, 42)),
    ]):
        rounded_rect(draw, (x, 285, x + 340, 770), 40, (255, 255, 255, 250), (224, 230, 238), 2)
        draw.ellipse((x + 80, 365, x + 260, 545), fill=(*color, 38), outline=color, width=5)
        draw.line((x + 170, 365, x + 170, 600), fill=color, width=10)
        draw.text((x + 45, 620), title, fill=(15, 23, 42), font=font(30))
        draw.text((x + 45, 670), price, fill=color, font=font(34))
    img.convert("RGB").save(ASSETS / "gear.jpg", quality=92)


def feature_highlights():
    w, h = 1400, 900
    img = gradient((w, h), (12, 18, 26), (26, 39, 53)).convert("RGBA")
    draw = ImageDraw.Draw(img)
    draw.text((100, 90), "精彩视频发布", fill=(255, 255, 255), font=font(58))
    draw.text((100, 162), "自动切片、封面生成、社区热榜。", fill=(166, 180, 194), font=font(30))
    for i in range(8):
        x = 100 + (i % 4) * 310
        y = 270 + (i // 4) * 240
        rounded_rect(draw, (x, y, x + 260, y + 175), 28, (245, 248, 252, 24), (255, 255, 255, 35), 2)
        draw.polygon([(x + 112, y + 62), (x + 112, y + 113), (x + 154, y + 87)], fill=(255, 255, 255, 220))
        draw.text((x + 28, y + 132), f"高光 {i+1:02d}", fill=(235, 241, 247), font=font(24))
    for _ in range(80):
        x = random.randint(0, w)
        y = random.randint(0, h)
        draw.point((x, y), fill=(255, 255, 255, random.randint(40, 120)))
    img.convert("RGB").save(ASSETS / "highlights.jpg", quality=92)


if __name__ == "__main__":
    hero()
    feature_recording()
    feature_community()
    feature_gear()
    feature_highlights()
    print("Generated assets in", ASSETS)

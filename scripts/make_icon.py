from PIL import Image, ImageDraw

S = 2048  # рисуем в 2x и уменьшаем до 1024 для сглаживания

def content(d, with_bg_shadow=True):
    k = 2
    def R(x0, y0, x1, y1): return [x0*k, y0*k, x1*k, y1*k]
    white = (255, 255, 255, 255)
    green = (31, 138, 89, 255)
    # тень под холодильником
    if with_bg_shadow:
        d.ellipse(R(352, 826, 672, 880), fill=(0, 0, 0, 45))
    # колпак шефа
    for cx, cy, r in [(432, 300, 82), (512, 265, 98), (592, 300, 82)]:
        d.ellipse(R(cx-r, cy-r, cx+r, cy+r), fill=white)
    d.rounded_rectangle(R(404, 320, 620, 410), radius=28*k, fill=white)
    d.line(R(404, 372, 620, 372), fill=(200, 232, 215, 255), width=8*k)
    # холодильник
    d.rounded_rectangle(R(362, 400, 662, 850), radius=44*k, fill=white)
    d.line(R(362, 560, 662, 560), fill=green, width=12*k)
    d.rounded_rectangle(R(396, 442, 412, 520), radius=8*k, fill=green)
    d.rounded_rectangle(R(396, 600, 412, 730), radius=8*k, fill=green)

# 1) обычная иконка: градиентный фон + рисунок
img = Image.new("RGBA", (S, S))
px = ImageDraw.Draw(img)
for y in range(S):
    t = y / S
    c = (int(61 + (31-61)*t), int(187 + (138-187)*t), int(130 + (89-130)*t), 255)
    px.line([(0, y), (S, y)], fill=c)
content(ImageDraw.Draw(img))
img.resize((1024, 1024), Image.LANCZOS).save("assets/icon/icon.png")

# 2) foreground для adaptive icon: прозрачный фон
fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
content(ImageDraw.Draw(fg), with_bg_shadow=False)
fg.resize((1024, 1024), Image.LANCZOS).save("assets/icon/icon_fg.png")
print("ok")

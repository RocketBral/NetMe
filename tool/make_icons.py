"""Gera os ícones do app a partir do logo e do símbolo (precisa do Pillow).

    python tool/make_icons.py
"""
import re
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / 'android/app/src/main/res'
RED = (229, 9, 20)
SVG = (ROOT / 'assets/symbol.svg').read_text(encoding='utf-8')
PATHS = re.findall(r'<path d="([^"]+)"', SVG)
W, H = map(float, re.search(r'viewBox="0 0 ([\d.]+) ([\d.]+)"', SVG).groups())
K, _, _, _, TX, TY = map(float, re.search(r'matrix\(([^)]+)\)', SVG)[1].split(','))


def outlines():
    """Contornos em pontos. O arquivo só usa M, L, C e Z absolutos."""
    for d in PATHS:
        pts, cur = [], (0, 0)
        for cmd, args in re.findall(r'([MLCZ])([^MLCZ]*)', d):
            n = [float(x) for x in re.findall(r'-?[\d.]+', args)]
            p = list(zip(n[::2], n[1::2]))
            if cmd == 'M':
                pts = p[:]
            elif cmd == 'L':
                pts += p
            elif cmd == 'C':
                for a, b, c in zip(p[::3], p[1::3], p[2::3]):
                    for i in range(1, 25):
                        t, u = i / 24, 1 - i / 24
                        pts.append(tuple(u**3 * o + 3 * u * u * t * x + 3 * u * t * t * y + t**3 * z
                                         for o, x, y, z in zip(cur, a, b, c)))
                    cur = c
            elif cmd == 'Z':
                yield [(x * K + TX, y * K + TY) for x, y in pts]
            if pts:
                cur = pts[-1]


def symbol(size, fill=1.0):
    """Máscara quadrada com o símbolo centralizado, ocupando [fill] da altura."""
    big = size * 8
    k = big * fill / H
    mask = Image.new('1', (big, big))
    for line in outlines():
        layer = Image.new('1', mask.size)
        ImageDraw.Draw(layer).polygon(
            [((x - W / 2) * k + big / 2, (y - H / 2) * k + big / 2) for x, y in line], fill=1)
        mask = ImageChops.logical_xor(mask, layer)
    return mask.convert('L').resize((size, size), Image.LANCZOS)


def rounded(img, radius):
    n = img.width
    m = Image.new('L', (n * 4, n * 4))
    ImageDraw.Draw(m).rounded_rectangle((0, 0, n * 4 - 1, n * 4 - 1), n * 4 * radius, fill=255)
    out = img.convert('RGBA')
    out.putalpha(m.resize((n, n), Image.LANCZOS))
    return out


def logo(size, width):
    """Logo inteiro sobre preto, com o nome ocupando [width] da largura."""
    src = Image.open(ROOT / 'assets/NetMe Logo.jpg').convert('RGB')
    x0, y0, x1, y1 = src.convert('L').point(lambda v: 255 if v > 60 else 0).getbbox()
    side = (x1 - x0) / width
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    canvas = Image.new('RGB', (round(side),) * 2)
    canvas.paste(src, (round(side / 2 - cx), round(side / 2 - cy)))
    return canvas.resize((size, size), Image.LANCZOS)


def small(size):
    """Abaixo de 48 px o nome não dá para ler: vai o símbolo."""
    img = Image.new('RGB', (size, size))
    img.paste(RED, (0, 0), symbol(size, .68))
    return rounded(img, .2)


def save_ico(path, images):
    images[-1].save(path, sizes=[i.size for i in images], append_images=images[:-1])


def main():
    app = [small(n) for n in (16, 20, 24, 32, 40)] + \
          [rounded(logo(n, .88), .18) for n in (48, 64, 128, 256)]
    save_ico(ROOT / 'windows/runner/resources/app_icon.ico', app)

    # Bandeja: só o símbolo, em vermelho, que aparece na barra clara e na escura.
    tray = []
    for n in (16, 20, 24, 32, 40, 48, 64):
        img = Image.new('RGBA', (n, n), RED + (0,))
        img.putalpha(symbol(n, .96))
        tray.append(img)
    save_ico(ROOT / 'assets/tray_icon.ico', tray)

    for name, dp in {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}.items():
        folder = RES / f'mipmap-{name}'
        rounded(logo(round(48 * dp), .88), .2).save(folder / 'ic_launcher.png')
        # O aparelho recorta a borda: o nome fica dentro dos 66 de 108 garantidos.
        logo(round(108 * dp), .58).save(folder / 'ic_launcher_foreground.png')

    def vector(size, view):
        dx, dy = (view - W) / 2 + TX, (view - H) / 2 + TY
        body = '\n'.join(f'        <path android:fillColor="#FFFFFFFF" android:fillType="evenOdd"\n'
                         f'            android:pathData="{p}"/>' for p in PATHS)
        return (f'<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
                f'    android:width="{size}dp" android:height="{size}dp"\n'
                f'    android:viewportWidth="{view:g}" android:viewportHeight="{view:g}">\n'
                f'    <group android:scaleX="{K}" android:scaleY="{K}"\n'
                f'        android:translateX="{dx:.3f}" android:translateY="{dy:.3f}">\n'
                f'{body}\n    </group>\n</vector>\n')

    (RES / 'drawable/ic_notification.xml').write_text(vector(24, H * 1.1), encoding='utf-8')
    (RES / 'drawable/ic_launcher_mono.xml').write_text(vector(108, H * 2.6), encoding='utf-8')
    v26 = RES / 'mipmap-anydpi-v26'
    v26.mkdir(exist_ok=True)
    (v26 / 'ic_launcher.xml').write_text(
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@android:color/black"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '    <monochrome android:drawable="@drawable/ic_launcher_mono"/>\n'
        '</adaptive-icon>\n', encoding='utf-8')


main()

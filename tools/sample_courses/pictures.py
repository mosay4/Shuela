"""Draws the sample courses' pictures (square-friendly covers without text + one picture per lesson).
Usage: python pictures.py OUTDIR CHROME_BINARY EMOJI_FONT(NotoColorEmoji.ttf, OFL)   → OUTDIR/<course>/cover.jpg, lesson1.jpg …
One sheet is rendered with headless Chromium, then cut with ImageMagick."""
import pathlib, subprocess, sys
OUT, CHROME, FONT = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2], pathlib.Path(sys.argv[3]).resolve().as_uri()
OUT.mkdir(parents=True, exist_ok=True)
W, H = 960, 720
# course: (dark, light, cover [main, small…], lessons [main, small…])
ART = {
 'marketing': ('#7d0102', '#e0452b', ['📣', '📈', '💬', '🎯'], [['🌐', '📱', '📣'], ['🎯', '👥', '🔎'], ['💬', '❤️', '👍'], ['📊', '📈', '🔍']]),
 'chinese': ('#5e1510', '#d2603f', ['🐉', '🏮', '🐼', '🥢'], [['🏮', '🌏', '📖'], ['🎵', '🗣️', '👂'], ['👋', '🤝', '😊'], ['🧮', '🔢', '✋']]),
 'ecommerce': ('#3a0006', '#b3121a', ['🛍️', '🛒', '💳', '📦'], [['🛒', '💻', '🌍'], ['💡', '🎁', '🔎'], ['🏪', '🎨', '💳'], ['🚚', '📦', '🎧']]),
}
def tile(a, b, main, small, big):
    pos = [(12, 14), (72, 12), (74, 62), (10, 64)]
    s = ''.join(f'<i style="left:{pos[k][0]}%;top:{pos[k][1]}%">{e}</i>' for k, e in enumerate(small))
    return f'<div class="t" style="background:radial-gradient(circle at 50% 42%,{b},{a})"><u></u><u class="v"></u><b style="font-size:{big}px">{main}</b>{s}</div>'
cells, names = [], []
for key, (a, b, cover, lessons) in ART.items():
    for n, art in enumerate([cover] + lessons):
        cells.append(tile(a, b, art[0], art[1:], 330)); names.append((key, f'lesson{n}.jpg' if n else 'cover.jpg'))
COLS = 5
(OUT / 'sheet.html').write_text(f'''<meta charset="utf-8"><style>@font-face{{font-family:E;src:url({FONT})}}body{{margin:0;font-family:E;width:{W*COLS}px;display:flex;flex-wrap:wrap}}
.t{{width:{W}px;height:{H}px;position:relative;overflow:hidden}}
.t b{{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;font-weight:400;filter:drop-shadow(0 26px 34px rgba(0,0,0,.4))}}
.t i{{position:absolute;font-style:normal;font-size:104px;filter:drop-shadow(0 12px 16px rgba(0,0,0,.35))}}
.t u{{position:absolute;left:50%;top:50%;width:640px;height:640px;margin:-320px;border-radius:50%;background:rgba(255,255,255,.08)}}
.t u.v{{width:470px;height:470px;margin:-235px;background:rgba(255,255,255,.1)}}</style>{''.join(cells)}''')
rows = (len(cells) + COLS - 1) // COLS
subprocess.run([CHROME, '--headless', '--no-sandbox', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files', '--virtual-time-budget=8000', f'--user-data-dir={OUT}/.profile', f'--window-size={W*COLS},{H*rows}', f'--screenshot={OUT}/sheet.png', (OUT / 'sheet.html').as_uri()], check=True, timeout=60, stderr=subprocess.DEVNULL)
for i, (key, name) in enumerate(names):
    (OUT / key).mkdir(exist_ok=True)
    size = '960x720' if name == 'cover.jpg' else '640x480'
    subprocess.run(['magick', f'{OUT}/sheet.png', '-crop', f'{W}x{H}+{i % COLS * W}+{i // COLS * H}', '+repage', '-resize', size, '-quality', '84', str(OUT / key / name)], check=True)
print('ok', len(names))

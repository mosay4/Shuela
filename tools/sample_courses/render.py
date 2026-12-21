"""Renders each sample lesson as an MP4 (1280x720, slides animated frame by frame) + a cover per course.
Usage: python render.py OUTDIR  (needs Playwright chromium and the ffmpeg static binary)."""
import json, subprocess, sys, os, pathlib
sys.path.insert(0, os.path.dirname(__file__))
from content import COURSES
from playwright.sync_api import sync_playwright
OUT = pathlib.Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True)
FF = '/root/wow-explainer/tools/ffmpeg-7.0.2-amd64-static/ffmpeg'
FPS = 12
COVER = '''<html dir="rtl"><head><meta charset="utf-8"><style>
@font-face{font-family:Cairo;font-weight:800;src:url(file:///root/shuela/packages/shuela_ui/assets/fonts/Cairo-ExtraBold.ttf)}
@font-face{font-family:Cairo;font-weight:700;src:url(file:///root/shuela/packages/shuela_ui/assets/fonts/Cairo-Bold.ttf)}
body{margin:0;width:1280px;height:720px;font-family:Cairo;background:linear-gradient(135deg,%s,%s);color:#fff;overflow:hidden;position:relative}
.clip{position:fixed;left:0;top:0;width:1280px;height:720px;overflow:hidden}
.ring{position:absolute;border-radius:50%%;border:2px solid rgba(255,255,255,.18)}
.icon{position:absolute;left:110px;top:170px;font-size:300px;filter:drop-shadow(0 30px 40px rgba(0,0,0,.35))}
.t{position:absolute;right:90px;top:200px;width:640px}
.t small{display:inline-block;background:rgba(255,255,255,.18);border-radius:14px;padding:6px 20px;font-weight:700;font-size:26px}
.t h1{font-size:76px;line-height:1.25;margin:22px 0 0;font-weight:800}
.f{position:absolute;right:90px;bottom:60px;display:flex;gap:12px;align-items:center;font-weight:800;font-size:30px;opacity:.9}
.f img{height:52px;filter:brightness(0) invert(1)}
</style></head><body>
<div class="clip"><div class="ring" style="width:900px;height:900px;left:-300px;top:-260px"></div><div class="ring" style="width:600px;height:600px;left:-150px;top:-110px"></div></div>
<div class="icon">%s</div><div class="t"><small>%s</small><h1>%s</h1></div>
<div class="f"><img src="file:///root/shuela/brand/flame-red.png">منصة شعلة</div></body></html>'''
with sync_playwright() as p:
    b = p.chromium.launch()
    pg = b.new_page(viewport={'width': 1280, 'height': 720})
    for c in COURSES:
        d = OUT / c['key']; d.mkdir(exist_ok=True)
        (d / 'cover.html').write_text(COVER % (c['accent'][0], c['accent'][1], c['icon'], c['category'][0], c['title'][0]))
        pg.goto((d / 'cover.html').resolve().as_uri())
        pg.wait_for_timeout(400); pg.screenshot(path=str(d / 'cover.jpg'), type='jpeg', quality=88)
        n = 0
        for si, (sname, lessons) in enumerate(c['sections']):
            for li, (title, points, _t) in enumerate(lessons):
                n += 1
                mp4 = d / f'lesson{n}.mp4'
                if mp4.exists(): continue
                lesson = {'course': c['title'][0], 'num': f'الدرس {n}', 'section': sname, 'title': title, 'points': points}
                (d / 'lesson.js').write_text('window.LESSON = ' + json.dumps(lesson, ensure_ascii=False) + ';')
                page = pathlib.Path(__file__).with_name('slides.html').read_text().replace('<script>', '<script src="lesson.js"></script><script>', 1)
                (d / 'lesson.html').write_text(page)
                pg.goto((d / 'lesson.html').resolve().as_uri()); pg.wait_for_timeout(500)
                total = pg.evaluate('window.TOTAL')
                ff = subprocess.Popen([FF, '-y', '-loglevel', 'error', '-f', 'image2pipe', '-framerate', str(FPS), '-i', '-',
                    '-f', 'lavfi', '-t', str(total), '-i', 'anoisesrc=d=%s:c=pink:a=0.0' % total,
                    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '30', '-pix_fmt', 'yuv420p', '-r', '24', '-movflags', '+faststart',
                    '-c:a', 'aac', '-b:a', '48k', '-shortest', str(mp4)], stdin=subprocess.PIPE)
                for f in range(int(total * FPS)):
                    pg.evaluate(f'window.renderAt({f / FPS})')
                    ff.stdin.write(pg.screenshot(type='jpeg', quality=85))
                ff.stdin.close(); ff.wait()
                print(mp4, round(total, 1), os.path.getsize(mp4) // 1024, 'KB', flush=True)
        # thumbnails per lesson = frame at the title
    b.close()

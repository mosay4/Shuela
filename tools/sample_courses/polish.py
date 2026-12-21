"""Gives the sample courses what the 21-12 design needs: picture without text, short card text, lesson
pictures and short texts. Goes through the admin API and never touches a text the owner already wrote.
Usage: python polish.py BASE_URL PICTURES_DIR"""
import json, os, pathlib, ssl, sys, urllib.request, uuid
sys.path.insert(0, os.path.dirname(__file__))
from content import COURSES
BASE, PICS = sys.argv[1].rstrip('/'), pathlib.Path(sys.argv[2])
CTX = ssl._create_unverified_context()  # local self-signed server
creds = dict(l.split('=', 1) for l in open(os.path.expanduser('~/.config/shuela/admin-owner.txt')).read().split() if '=' in l)
TOKEN = None
CARD = {'marketing': ('خطّط لحملتك الأولى وقِس نتائجها', 'Plan your first campaign and measure it'), 'chinese': ('تعلّم النطق والتحيات والأرقام', 'Learn pronunciation, greetings and numbers'), 'ecommerce': ('أنشئ متجرك وابدأ أول طلب', 'Build your store and get your first order')}
SHORT = {'marketing': ['كيف تصل إلى عميلك الأول؟', 'حدّد اهتمامات عملائك واحتياجاتهم', 'اختر المنصة وضع خطة محتوى ثابتة', 'اقرأ الأرقام وحسّن أداء إعلانك'],
 'chinese': ['تعرّف على الماندرين ونظام كتابتها', 'ميّز النغمات التي تغيّر المعنى', 'سلّم وعرّف بنفسك بجمل بسيطة', 'عُدّ من واحد إلى عشرة بثقة'],
 'ecommerce': ['كيف يعمل البيع عبر الإنترنت؟', 'اختر منتجًا يحلّ مشكلة حقيقية', 'جهّز متجرك وصفحات منتجاتك', 'أوصل الطلب وابنِ ثقة عميلك']}

def call(method, path, body=None, raw=None, ctype=None):
    h = {'x-admin': '1', 'accept': 'application/json'}
    if TOKEN: h['authorization'] = 'Bearer ' + TOKEN
    data = raw
    if body is not None: data = json.dumps(body).encode(); ctype = 'application/json'
    if ctype: h['content-type'] = ctype
    try:
        with urllib.request.urlopen(urllib.request.Request(BASE + path, data=data, method=method, headers=h), context=CTX, timeout=60) as r: return json.loads(r.read() or b'null')
    except urllib.error.HTTPError as e: raise SystemExit(f'{method} {path} -> {e.code} {e.read()[:300]!r}')

def image(kind, path):
    b = uuid.uuid4().hex
    raw = f'--{b}\r\nContent-Disposition: form-data; name="file"; filename="{path.name}"\r\nContent-Type: image/jpeg\r\n\r\n'.encode() + path.read_bytes() + f'\r\n--{b}--\r\n'.encode()
    return call('POST', f'/api/v1/admin/uploads/{kind}', raw=raw, ctype=f'multipart/form-data; boundary={b}')['fileId']

TOKEN = call('POST', '/api/v1/admin/auth/login', {'username': creds['username'], 'password': creds['password']})['token']
ids = {x['titleAr']: x['id'] for x in call('GET', '/api/v1/admin/courses')}
for c in COURSES:
    key, cid = c['key'], ids.get(c['title'][0])
    if not cid: continue
    d = call('GET', f'/api/v1/admin/courses/{cid}')
    if d['cardAr']: print('skip', key); continue
    d.update(cover=image('cover', PICS / key / 'cover.jpg'), cardAr=CARD[key][0], cardEn=CARD[key][1])
    call('PUT', f'/api/v1/admin/courses/{cid}', d)
    n = 0
    for s in d['sections']:
        for l in s['lessons']:
            n += 1
            if l['deletedAt'] or l['thumb'] or l['shortAr'] or n > 4: continue
            l.update(thumb=image('thumb', PICS / key / f'lesson{n}.jpg'), shortAr=SHORT[key][n - 1], isRequired=bool(l['isRequired']))
            call('PUT', f"/api/v1/admin/courses/{cid}/lessons/{l['id']}", l)
    print('done', key, n)
call('POST', '/api/v1/admin/auth/logout')

"""Uploads the sample courses through the admin API (same calls the admin app makes).
Usage: python upload.py BASE_URL RENDER_DIR   (admin creds read from ~/.config/shuela/admin-owner.txt)."""
import json, os, ssl, sys, urllib.request, uuid, pathlib
sys.path.insert(0, os.path.dirname(__file__))
from content import COURSES
BASE, RENDER = sys.argv[1].rstrip('/'), pathlib.Path(sys.argv[2])
CTX = ssl._create_unverified_context()  # local self-signed server
creds = dict(l.split('=', 1) for l in open(os.path.expanduser('~/.config/shuela/admin-owner.txt')).read().split() if '=' in l)
TOKEN = None

def call(method, path, body=None, raw=None, ctype=None):
    h = {'x-admin': '1', 'accept': 'application/json'}
    if TOKEN: h['authorization'] = 'Bearer ' + TOKEN
    data = None
    if body is not None: data = json.dumps(body).encode(); h['content-type'] = 'application/json'
    if raw is not None: data = raw; h['content-type'] = ctype
    r = urllib.request.Request(BASE + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(r, context=CTX, timeout=120) as res: return json.loads(res.read() or b'null')
    except urllib.error.HTTPError as e: raise SystemExit(f'{method} {path} -> {e.code} {e.read()[:400]!r}')

def upload_image(kind, path):
    b = uuid.uuid4().hex
    raw = (f'--{b}\r\nContent-Disposition: form-data; name="file"; filename="{path.name}"\r\nContent-Type: image/jpeg\r\n\r\n').encode() + path.read_bytes() + f'\r\n--{b}--\r\n'.encode()
    return call('POST', f'/api/v1/admin/uploads/{kind}', raw=raw, ctype=f'multipart/form-data; boundary={b}')['fileId']

TOKEN = call('POST', '/api/v1/admin/auth/login', {'username': creds['username'], 'password': creds['password']})['token']
inst = next((i['id'] for i in call('GET', '/api/v1/admin/instructors') or [] if i.get('nameAr', i.get('name_ar')) == 'فريق شعلة التعليمي'), None) or call('POST', '/api/v1/admin/instructors', {'nameAr': 'فريق شعلة التعليمي', 'nameEn': 'Shuela Team', 'bioAr': 'محتوى تجريبي من إعداد فريق منصة شعلة لعرض شكل الدورات.', 'bioEn': 'Sample content by the Shuela team.'})['id']
done = {x.get('titleAr') for x in call('GET', '/api/v1/admin/courses') or []}
for c in COURSES:
    if c['title'][0] in done: print('skip', c['key']); continue
    d = RENDER / c['key']
    cat = next((x['id'] for x in call('GET', '/api/v1/admin/categories') or [] if x.get('nameAr', x.get('name_ar')) == c['category'][0]), None) or call('POST', '/api/v1/admin/categories', {'nameAr': c['category'][0], 'nameEn': c['category'][1]})['id']
    cover = upload_image('cover', d / 'cover.jpg')
    cid = call('POST', '/api/v1/admin/courses', {'titleAr': c['title'][0], 'titleEn': c['title'][1], 'summaryAr': c['summary'][0], 'summaryEn': c['summary'][1],
        'outcomes': [{'ar': x} for x in c['outcomes']], 'features': [{'ar': x} for x in c['features']], 'level': c['level'], 'categoryId': cat, 'instructorId': inst, 'cover': cover})['id']
    call('PUT', f'/api/v1/admin/courses/{cid}/prices', {'prices': [{'currency': cur, 'price': p, 'compare': cmp, 'renew': p} for cur, p, cmp in c['prices']]})
    n = 0
    for sname, lessons in c['sections']:
        sid = call('POST', f'/api/v1/admin/courses/{cid}/sections', {'titleAr': sname})['id']
        for title, points, transcript in lessons:
            n += 1
            lid = call('POST', f'/api/v1/admin/courses/{cid}/lessons', {'sectionId': sid, 'titleAr': title, 'descriptionAr': ' • '.join(points), 'durationSec': 33, 'transcript': transcript})['id']
            call('PUT', f'/api/v1/admin/lessons/{lid}/video?durationSec=33', raw=(d / f'lesson{n}.mp4').read_bytes(), ctype='video/mp4')
    for text, ok in c['tf']:
        call('POST', f'/api/v1/admin/courses/{cid}/exam/questions', {'kind': 'tf', 'textAr': text, 'correct': ok})
    for text, choices, _ in c['mcq']:
        # The right answer is written first in content.py; rotate so it is not always the first choice.
        k = (len(text) % 4)
        order = choices[k:] + choices[:k]
        call('POST', f'/api/v1/admin/courses/{cid}/exam/questions', {'kind': 'mcq', 'textAr': text, 'choices': [{'id': f'c{i+1}', 'ar': ch} for i, ch in enumerate(order)], 'correct': f'c{order.index(choices[0]) + 1}'})
    print(c['key'], 'exam', call('POST', f'/api/v1/admin/courses/{cid}/exam/publish', {}))
    call('PUT', f'/api/v1/admin/courses/{cid}/status', {'status': 'published'})
    print('published', c['title'][0], cid, flush=True)

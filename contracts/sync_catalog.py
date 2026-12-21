"""contracts/ui_catalog.json is the single source: edit it, then run this file.
It checks the catalog and copies it into the shared Flutter package (the apps bundle that copy).
  python3 contracts/sync_catalog.py            check + copy
  python3 contracts/sync_catalog.py --check    check only; fails when the copy is stale"""
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
src, dst = root / 'contracts/ui_catalog.json', root / 'packages/shuela_ui/assets/ui_catalog.json'
doc = json.loads(src.read_text())
bad = [k for k, t in doc['texts'].items() if not t.get('ar') or not t.get('en') or len(t['ar']) > t['max'] or len(t['en']) > t['max']]
bad += [k for k, r in doc['rules'].items() for d in (r['default'] if isinstance(r['default'], list) else [r['default']]) if not r['min'] <= d <= r['max']]
if doc['fonts'] != ['Cairo'] or doc['theme']['fontFamily'] != 'Cairo': bad.append('fonts')
if bad: sys.exit(f'catalog errors: {bad}')
if '--check' in sys.argv:
    if src.read_bytes() != dst.read_bytes(): sys.exit('packages/shuela_ui/assets/ui_catalog.json is stale: run contracts/sync_catalog.py')
else: dst.write_bytes(src.read_bytes())
print('catalog ok', len(doc['texts']), 'texts')

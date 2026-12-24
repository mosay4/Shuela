import { test } from 'node:test';
import assert from 'node:assert/strict';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadCatalog, validateDoc, effectiveRules, diffDocs } from '../../src/services/config.ts';

const cat = loadCatalog(resolve(dirname(fileURLToPath(import.meta.url)), '../../../contracts/ui_catalog.json'));

test('catalog defaults follow the spec', () => {
  const r = effectiveRules(cat, {});
  assert.equal(r['subscription.defaultDays'], 30);
  assert.equal(r['completion.thresholdPct'], 25);
  assert.equal(r['exam.passPct'], 70);
  assert.deepEqual([r['exam.resultDelayHours'], r['exam.certDelayHours']], [24, 72]);
  assert.equal(r['exam.resultDelayHours'], 24);
  assert.equal(r['exam.attempts'], 2);
});

test('rejects unknown keys, out-of-range rules, hidden required exits and broken destinations', () => {
  const errs = validateDoc(cat, {
    texts: { ar: { 'nope.key': 'x', 'home.subscribe': '' } },
    rules: { 'exam.passPct': 150 },
    elements: { 'account.support': { hidden: true }, 'player.save_btn': { action: 'run_code' }, 'account.about': { action: 'open_page', target: 'missing' } },
    homeOrder: ['home.banners', 'home.farouq'],
    theme: { 'light.primary': '#FF0000', fontFamily: 'Comic' },
  });
  for (const needle of ['unknown text key', 'empty text', 'rule exam.passPct', 'cannot be hidden', 'unsupported action', 'page missing', 'courses section', 'brand red', 'not bundled'])
    assert.ok(errs.some((e) => e.includes(needle)), `expected error containing "${needle}" in ${JSON.stringify(errs)}`);
});

test('accepts a valid document and allows brand red opacity only', () => {
  assert.deepEqual(validateDoc(cat, { texts: { ar: { 'home.subscribe': 'سجّل الآن' } }, theme: { 'light.primary': '#A00102CC' }, homeOrder: ['home.courses', 'home.banners'] }), []);
});

test('rejects a page button that loops to itself', () => {
  const errs = validateDoc(cat, { pages: { promo: { title: { ar: 'x', en: 'x' }, blocks: [{ kind: 'button', action: 'open_page', target: 'promo' }] } } });
  assert.ok(errs.some((e) => e.includes('loops')));
});

test('diff lists changed paths', () => {
  assert.deepEqual(diffDocs({ a: { b: 1 } }, { a: { b: 2 }, c: 3 }).map((d) => d.path).sort(), ['a.b', 'c']);
});

test('every catalog text has Arabic and English and respects its max length', () => {
  for (const [k, t] of Object.entries(cat.texts)) {
    assert.ok(t.ar && t.en, k);
    assert.ok(t.ar.length <= t.max && t.en.length <= t.max, k);
  }
});

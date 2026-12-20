import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mergeRanges, addRanges, covered } from '../../src/services/progress.ts';
import { grade } from '../../src/services/exam.ts';

test('merges overlapping and adjacent ranges without double counting', () => {
  assert.deepEqual(mergeRanges([[10, 20], [0, 5], [15, 30], [31, 40]]), [[0, 5], [10, 40]]);
  assert.equal(covered(mergeRanges([[0, 100], [0, 100], [50, 60]])), 100);
});

test('repeating the same part never adds coverage', () => {
  let r = addRanges([], [[0, 60]], 600, 1000);
  r = addRanges(r, [[0, 60], [10, 50]], 600, 1000);
  assert.equal(covered(r), 60);
});

test('credited seconds are bounded by the time budget (no forged full watch)', () => {
  const r = addRanges([], [[0, 600]], 600, 135);
  assert.equal(covered(r), 135);
});

test('ranges are clamped to the real duration', () => {
  assert.deepEqual(addRanges([], [[-5, 900]], 300, 10_000), [[0, 300]]);
});

const qs = Array.from({ length: 25 }, (_, i) => ({ id: `q${i}`, kind: 'mcq' as const, text_ar: '', text_en: '', choices: [], correct: 'a' }));
const ans = (n: number) => Object.fromEntries(qs.map((q, i) => [q.id, i < n ? 'a' : 'b']));

test('17 correct of 25 = 68% fails, 18 = 72% passes at 70%', () => {
  assert.deepEqual([grade(qs, ans(17), 70).passed, grade(qs, ans(17), 70).scorePct], [false, 68]);
  assert.deepEqual([grade(qs, ans(18), 70).passed, grade(qs, ans(18), 70).scorePct], [true, 72]);
});

test('pass comparison is exact, without rounding', () => {
  const q3 = qs.slice(0, 3); // 2/3 = 66.666…%
  assert.equal(grade(q3, ans(2), 67).passed, false);
  assert.equal(grade(q3, ans(2), 66).passed, true);
});

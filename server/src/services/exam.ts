// Final exam (spec §08): published immutable versions, frozen random layout per attempt,
// idempotent submission, secret instant grading, result + certificate released by a durable job
// exactly resultDelayHours after the server first accepted the submission.
import { randomInt } from 'node:crypto';
import type { Ctx, Deps } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { bad, conflict, forbidden, notFound } from '../lib/http.ts';
import { newId } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { auditStmt, parse } from './audit.ts';
import { rules } from './config.ts';
import { subscriptionState } from './entitlement.ts';
import { examGate } from './progress.ts';
import { notifyAdmins, notifyUser } from './notify.ts';

const HOUR = 3_600_000;

interface VQ { id: string; kind: 'tf' | 'mcq'; text_ar: string; text_en: string; choices: { id: string; ar: string; en: string }[]; correct: string }
interface ExamPolicy { passPct: number; resultDelayHours: number; attempts: number }

/** Choices always appear in their fixed place: صح above خطأ, then A B C D as the admin wrote them.
 *  Applied when reading too, so attempts that started with a mixed order are tidy as well. */
const fixedChoices = (q: VQ) => (q.kind === 'tf' ? [...q.choices].sort((a, b) => (a.id === 't' ? 0 : 1) - (b.id === 't' ? 0 : 1)) : q.choices);

function shuffle<T>(a: T[]): T[] {
  const x = [...a];
  for (let i = x.length - 1; i > 0; i--) { const j = randomInt(i + 1); [x[i], x[j]] = [x[j], x[i]]; }
  return x;
}

// ── Admin: bank & publishing ──

export function validateQuestion(body: any) {
  const kind = v.oneOf(body.kind, 'kind', ['tf', 'mcq'] as const);
  const textAr = v.str(body.textAr, 'textAr', { max: 1000 });
  const textEn = v.optStr(body.textEn, 'textEn', 1000) ?? '';
  let choices: { id: string; ar: string; en: string }[];
  if (kind === 'tf') choices = [{ id: 't', ar: 'صح', en: 'True' }, { id: 'f', ar: 'خطأ', en: 'False' }];
  else {
    if (!Array.isArray(body.choices) || body.choices.length < 2 || body.choices.length > 6) throw bad('mcq_choices', 'سؤال الاختيار يحتاج من خيارين إلى ستة خيارات');
    choices = body.choices.map((ch: any, i: number) => ({ id: String(ch.id ?? `c${i + 1}`).slice(0, 8), ar: v.str(ch.ar, `choice${i + 1}`, { max: 300 }), en: v.optStr(ch.en, 'choice', 300) ?? '' }));
    if (new Set(choices.map((x) => x.id)).size !== choices.length) throw bad('choice_ids', 'معرّفات الخيارات مكررة');
  }
  const correct = v.str(body.correct, 'correct', { max: 8 });
  if (!choices.some((ch) => ch.id === correct)) throw bad('correct_required', 'حدد الإجابة الصحيحة');
  return { kind, textAr, textEn, choices, correct };
}

async function currentBank(deps: Deps, courseId: string): Promise<VQ[]> {
  const qs = await deps.db.all<any>('SELECT * FROM exam_questions WHERE course_id = ? AND deleted_at IS NULL ORDER BY sort, created_at', [courseId]);
  return qs.map((q) => ({ id: q.id, kind: q.kind, text_ar: q.text_ar, text_en: q.text_en, choices: parse(q.choices, []), correct: q.correct_choice }));
}

/** The administration decides how many questions there are; one is enough to publish. */
export async function bankStatus(deps: Deps, courseId: string) {
  const qs = await currentBank(deps, courseId);
  const tf = qs.filter((q) => q.kind === 'tf').length, mcq = qs.filter((q) => q.kind === 'mcq').length;
  const latest = await deps.db.get<any>('SELECT version, created_at, questions FROM exam_versions WHERE course_id = ? ORDER BY version DESC LIMIT 1', [courseId]);
  const live = parse<VQ[]>(latest?.questions, []);
  const plain = (x: VQ[]) => JSON.stringify([...x].sort((a, b) => (a.id < b.id ? -1 : 1)));
  return { count: qs.length, tf, mcq, complete: qs.length > 0, publishedCount: live.length, changed: plain(live) !== plain(qs), publishedVersion: latest?.version ?? 0, publishedAt: latest?.created_at ?? null };
}

export async function publishExam(c: Ctx, courseId: string) {
  const st = await bankStatus(c.deps, courseId);
  if (!st.complete) throw bad('exam_empty', 'أضف سؤالًا واحدًا على الأقل', st);
  const questions = await currentBank(c.deps, courseId);
  const version = st.publishedVersion + 1;
  const id = newId();
  await c.deps.db.batch([
    { sql: 'INSERT INTO exam_versions(id,course_id,version,questions,created_by,created_at) VALUES (?,?,?,?,?,?)', params: [id, courseId, version, JSON.stringify(questions), c.admin!.id, c.deps.clock.now()] },
    auditStmt(c, 'exam.publish', 'course', courseId, { version }),
  ]);
  return { version };
}

// ── Student ──

async function currentAttempts(deps: Deps, userId: string, courseId: string, cycle: number) {
  return deps.db.all<any>('SELECT * FROM exam_attempts WHERE user_id = ? AND course_id = ? AND cycle = ? ORDER BY attempt_no', [userId, courseId, cycle]);
}

/** Single place that decides what the exam card shows — never leaks the result before publication. */
export async function examState(deps: Deps, userId: string, courseId: string) {
  const st = await subscriptionState(deps, userId, courseId);
  if (!st.sub) return { state: 'locked' as const, reason: 'not_subscribed' };
  const attempts = await currentAttempts(deps, userId, courseId, st.sub.cycle);
  // Published result of any cycle that passed stays visible forever.
  const passed = await deps.db.get<any>('SELECT * FROM exam_attempts WHERE user_id = ? AND course_id = ? AND passed = 1 AND published_at IS NOT NULL ORDER BY submitted_at DESC LIMIT 1', [userId, courseId]);
  if (passed) {
    const cert = await deps.db.get<any>("SELECT code FROM certificates WHERE attempt_id = ? AND status = 'valid'", [passed.id]);
    return { state: 'passed' as const, attemptId: passed.id, scorePct: passed.score_pct, certificateCode: cert?.code ?? null };
  }
  const open = attempts.find((a) => a.status === 'in_progress');
  if (open) return { state: st.state === 'active' ? 'in_progress' as const : 'frozen' as const, attemptId: open.id };
  const waiting = attempts.find((a) => a.status === 'submitted' && !a.published_at);
  if (waiting) return { state: 'awaiting_result' as const, attemptId: waiting.id }; // the time stays with the administration
  const policy = attempts[0] ? parse<ExamPolicy | null>(attempts[0].policy, null) : null;
  const maxAttempts = policy?.attempts ?? (await rules(deps))['exam.attempts'];
  const failed = attempts.filter((a) => a.status === 'submitted' && a.published_at && a.passed === 0);
  const last = failed[failed.length - 1];
  if (failed.length >= maxAttempts) return { state: 'failed_final' as const, attemptId: last.id, scorePct: last.score_pct };
  if (st.state !== 'active') return { state: 'locked' as const, reason: 'expired', lastFailedAttemptId: last?.id ?? null };
  if (last) return { state: 'failed_can_retake' as const, attemptId: last.id, scorePct: last.score_pct, attemptsLeft: maxAttempts - failed.length };
  if (!(await examGate(deps, userId, courseId))) return { state: 'locked' as const, reason: 'lessons' };
  const ver = await deps.db.get('SELECT 1 FROM exam_versions WHERE course_id = ?', [courseId]);
  if (!ver) return { state: 'locked' as const, reason: 'not_published' };
  return { state: 'ready' as const };
}

/** Is any attempt in progress on the account? Farouq is disabled account-wide while one is active (not frozen). */
export async function activeAttemptCourse(deps: Deps, userId: string): Promise<string | null> {
  const rows = await deps.db.all<any>("SELECT course_id FROM exam_attempts WHERE user_id = ? AND status = 'in_progress'", [userId]);
  for (const r of rows) if ((await subscriptionState(deps, userId, r.course_id)).state === 'active') return r.course_id;
  return null;
}

export async function startExam(c: Ctx, courseId: string, body: any = {}) {
  const uid = c.user!.id;
  const state = await examState(c.deps, uid, courseId);
  if (state.state === 'in_progress') return attemptView(c.deps, state.attemptId!, uid);
  if (state.state !== 'ready' && state.state !== 'failed_can_retake') throw forbidden('exam_not_available', 'الاختبار غير متاح حاليًا', state);
  const user = await c.deps.db.get<any>('SELECT name_confirmed_at FROM users WHERE id = ?', [uid]);
  if (!user.name_confirmed_at && !v.bool(body?.nameConfirmed)) {
    throw forbidden('name_confirmation_required', 'أكّد اسمك قبل بدء الاختبار');
  }
  const sub = (await subscriptionState(c.deps, uid, courseId)).sub!;
  const prior = await currentAttempts(c.deps, uid, courseId, sub.cycle);
  const now = c.deps.clock.now();
  let versionId: string, layout: any, policy: ExamPolicy;
  if (prior.length) {
    // Second attempt: same question version, same key, same frozen policy (spec §08/§09.1).
    versionId = prior[0].exam_version_id;
    policy = parse(prior[0].policy, null)!;
    layout = parse(prior[0].layout, null);
  } else {
    const ver = await c.deps.db.get<any>('SELECT * FROM exam_versions WHERE course_id = ? ORDER BY version DESC LIMIT 1', [courseId]);
    const r = await rules(c.deps);
    policy = { passPct: r['exam.passPct'], resultDelayHours: r['exam.resultDelayHours'], attempts: r['exam.attempts'] };
    versionId = ver.id;
    const qs: VQ[] = parse(ver.questions, []);
    layout = shuffle(qs).map((q) => ({ q: q.id, c: fixedChoices(q).map((ch) => ch.id) }));
  }
  const id = newId();
  try {
    await c.deps.db.batch([
      { sql: 'INSERT INTO exam_attempts(id,user_id,course_id,cycle,attempt_no,exam_version_id,policy,layout,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        params: [id, uid, courseId, sub.cycle, prior.length + 1, versionId, JSON.stringify(policy), JSON.stringify(layout), now, now] },
      { sql: 'UPDATE users SET name_confirmed_at = COALESCE(name_confirmed_at, ?) WHERE id = ?', params: [now, uid] },
      auditStmt(c, 'exam.start', 'course', courseId, { attemptNo: prior.length + 1 }),
    ]);
  } catch (e) {
    if (String(e).includes('UNIQUE')) { // double tap: return the attempt that won
      const a = (await currentAttempts(c.deps, uid, courseId, sub.cycle)).find((x) => x.status === 'in_progress');
      if (a) return attemptView(c.deps, a.id, uid);
    }
    throw e;
  }
  return attemptView(c.deps, id, uid);
}

/** Display data only: never contains the key. Layout and choice ids are stable across resumes. */
export async function attemptView(deps: Deps, id: string, userId: string) {
  const a = await deps.db.get<any>('SELECT * FROM exam_attempts WHERE id = ? AND user_id = ?', [id, userId]);
  if (!a) throw notFound('attempt_not_found');
  const ver = await deps.db.get<any>('SELECT questions FROM exam_versions WHERE id = ?', [a.exam_version_id]);
  const byId = new Map(parse<VQ[]>(ver.questions, []).map((q) => [q.id, q]));
  const layout = parse<{ q: string; c: string[] }[]>(a.layout, []);
  const questions = layout.map(({ q }) => {
    const src = byId.get(q)!;
    return { id: q, kind: src.kind, text: { ar: src.text_ar, en: src.text_en }, choices: fixedChoices(src).map((ch) => ({ id: ch.id, ar: ch.ar, en: ch.en })) };
  });
  return { id: a.id, courseId: a.course_id, attemptNo: a.attempt_no, status: a.status, answers: parse(a.answers, {}), questions, total: questions.length };
}

async function loadOwnAttempt(c: Ctx, id: string) {
  const a = await c.deps.db.get<any>('SELECT * FROM exam_attempts WHERE id = ? AND user_id = ?', [id, c.user!.id]);
  if (!a) throw notFound('attempt_not_found');
  return a;
}

export async function saveAnswers(c: Ctx, id: string, body: any) {
  const a = await loadOwnAttempt(c, id);
  if (a.status !== 'in_progress') throw conflict('attempt_closed', 'تم تسليم هذا الاختبار');
  if ((await subscriptionState(c.deps, c.user!.id, a.course_id)).state !== 'active') throw forbidden('attempt_frozen', 'انتهى اشتراكك. إجاباتك محفوظة حتى التجديد');
  const layout = parse<{ q: string; c: string[] }[]>(a.layout, []);
  const answers = parse<Record<string, string>>(a.answers, {});
  const incoming = body.answers && typeof body.answers === 'object' ? body.answers : {};
  for (const [qid, cid] of Object.entries(incoming)) {
    const slot = layout.find((l) => l.q === qid);
    if (!slot) continue;
    if (cid === null) delete answers[qid];
    else if (typeof cid === 'string' && slot.c.includes(cid)) answers[qid] = cid;
  }
  await c.deps.db.run("UPDATE exam_attempts SET answers = ?, updated_at = ? WHERE id = ? AND status = 'in_progress'", [JSON.stringify(answers), c.deps.clock.now(), id]);
  return { answered: Object.keys(answers).length, total: layout.length };
}

/** Exact comparison without rounding: correct/total*100 >= passPct ⇔ correct*100 >= passPct*total. */
export function grade(questions: VQ[], answers: Record<string, string>, passPct: number) {
  const correct = questions.filter((q) => answers[q.id] === q.correct).length;
  const total = questions.length;
  return { correct, total, scorePct: total ? (correct * 100) / total : 0, passed: correct * 100 >= passPct * total };
}

export async function submit(c: Ctx, id: string, body: any) {
  const a = await loadOwnAttempt(c, id);
  if (a.status === 'submitted') return { ok: true, alreadySubmitted: true }; // resend → no new attempt, no clock reset
  if ((await subscriptionState(c.deps, c.user!.id, a.course_id)).state !== 'active') throw forbidden('attempt_frozen', 'انتهى اشتراكك قبل التسليم. إجاباتك محفوظة حتى التجديد');
  if (body?.answers) await saveAnswers(c, id, body);
  const fresh = await loadOwnAttempt(c, id);
  const ver = await c.deps.db.get<any>('SELECT questions FROM exam_versions WHERE id = ?', [fresh.exam_version_id]);
  const policy = parse<ExamPolicy>(fresh.policy, null as any);
  const g = grade(parse<VQ[]>(ver.questions, []), parse(fresh.answers, {}), policy.passPct);
  const now = c.deps.clock.now();
  const availableAt = now + policy.resultDelayHours * HOUR;
  const res = await c.deps.db.batch([
    { sql: "UPDATE exam_attempts SET status = 'submitted', submitted_at = ?, correct_count = ?, score_pct = ?, passed = ?, result_available_at = ?, updated_at = ? WHERE id = ? AND status = 'in_progress'",
      params: [now, g.correct, g.scorePct, g.passed ? 1 : 0, availableAt, now, id] },
    { sql: "INSERT INTO jobs(id,kind,dedupe_key,run_at,payload,created_at) SELECT ?,?,?,?,?,? WHERE EXISTS (SELECT 1 FROM exam_attempts WHERE id = ? AND submitted_at = ?) ON CONFLICT(dedupe_key) DO NOTHING",
      params: [newId(), 'publish_result', `result:${id}`, availableAt, JSON.stringify({ attemptId: id }), now, id, now] },
    auditStmt(c, 'exam.submit', 'attempt', id),
  ]);
  if (res[0].changes) {
    const who = await c.deps.db.get<any>('SELECT u.full_name AS name, co.title_ar AS course FROM users u, courses co WHERE u.id = ? AND co.id = ?', [a.user_id, a.course_id]);
    await notifyUser(c.deps, a.user_id, 'exam', 'تم استلام اختبارك', 'سيتم تسليمك النتيجة فور الانتهاء من تصحيحها', `learn:${a.course_id}`, `sub:${id}`);
    await notifyAdmins(c.deps, 'exam', g.passed ? `نجح ${who?.name ?? 'طالب'} في الاختبار` : `لم يجتز ${who?.name ?? 'طالب'} الاختبار`, `${who?.course ?? ''} — النتيجة ${Math.round(g.scorePct)}%`, `exams/${id}`);
  }
  return { ok: true, alreadySubmitted: res[0].changes === 0 };
}

/** Durable job: publishes the stored result at its time; a pass schedules the certificate. */
export async function publishResult(deps: Deps, attemptId: string) {
  const a = await deps.db.get<any>('SELECT * FROM exam_attempts WHERE id = ?', [attemptId]);
  if (!a || a.status !== 'submitted' || a.published_at) return;
  const now = deps.clock.now();
  if (now < a.result_available_at) throw new Error('not_due');
  const certAt = a.passed ? now + (await rules(deps))['exam.certDelayHours'] * HOUR : null;
  const stmts: Stmt[] = [{ sql: 'UPDATE exam_attempts SET published_at = ?, certificate_due_at = ? WHERE id = ? AND published_at IS NULL', params: [now, certAt, attemptId] }];
  if (certAt) stmts.push({ sql: 'INSERT INTO jobs(id,kind,dedupe_key,run_at,payload,created_at) VALUES (?,?,?,?,?,?) ON CONFLICT(dedupe_key) DO NOTHING', params: [newId(), 'issue_certificate', `cert:${attemptId}`, certAt, JSON.stringify({ attemptId }), now] });
  await deps.db.batch(stmts);
  const course = await deps.db.get<any>('SELECT title_ar FROM courses WHERE id = ?', [a.course_id]);
  const pct = `${Math.round(a.score_pct)}%`, title = course?.title_ar ?? '';
  await notifyUser(deps, a.user_id, 'result', a.passed ? `مبروك لقد نجحت 🥳 نتيجتك ${pct}` : `نتيجة اختبارك: ${pct}`,
    a.passed ? `اجتزت اختبار «${title}». نفخر بك!` : `لم تجتز اختبار «${title}» هذه المرة. راجع أخطاءك وواصل التعلّم، فالاستمرار والاجتهاد يصنعان الفرق وأنت قادر على النجاح`, `result:${attemptId}`, `res:${attemptId}`);
}

/** Every question of an attempt with the student's answer next to the right one. */
function reviewOf(a: any, questions: VQ[]) {
  const qs = new Map(questions.map((q) => [q.id, q]));
  const answers = parse<Record<string, string>>(a.answers, {});
  return parse<{ q: string }[]>(a.layout, []).map(({ q }) => {
    const src = qs.get(q)!;
    return { id: q, kind: src.kind, text: { ar: src.text_ar, en: src.text_en }, choices: fixedChoices(src).map((ch) => ({ id: ch.id, ar: ch.ar, en: ch.en })), answer: answers[q] ?? null, correct: src.correct };
  });
}

// ── Admin: submitted exams and when each result goes out ──

const ATTEMPT_COLS = `a.id, a.attempt_no AS attemptNo, a.correct_count AS correct, json_array_length(a.layout) AS total, a.score_pct AS scorePct, a.passed, a.submitted_at AS submittedAt,
  a.result_available_at AS availableAt, a.certificate_due_at AS certificateDueAt, a.published_at AS publishedAt, a.released_by AS releasedBy, u.id AS userId, u.full_name AS name, u.public_id AS publicId, co.id AS courseId, co.title_ar AS course`;

export async function listAttempts(c: Ctx) {
  const done = c.url.searchParams.get('status') === 'sent';
  const course = c.url.searchParams.get('courseId') ?? '';
  return c.deps.db.all(`SELECT ${ATTEMPT_COLS} FROM exam_attempts a JOIN users u ON u.id = a.user_id JOIN courses co ON co.id = a.course_id
    WHERE a.status = 'submitted' AND a.published_at IS ${done ? 'NOT NULL' : 'NULL'} AND (? = '' OR a.course_id = ?) ORDER BY a.submitted_at ${done ? 'DESC' : 'ASC'} LIMIT 200`, [course, course]);
}

export async function attemptForAdmin(c: Ctx, id: string) {
  const a = await c.deps.db.get<any>(`SELECT ${ATTEMPT_COLS}, a.answers, a.layout, a.exam_version_id, a.policy FROM exam_attempts a JOIN users u ON u.id = a.user_id JOIN courses co ON co.id = a.course_id WHERE a.id = ? AND a.status = 'submitted'`, [id]);
  if (!a) throw notFound('attempt_not_found');
  const ver = await c.deps.db.get<any>('SELECT questions FROM exam_versions WHERE id = ?', [a.exam_version_id]);
  const { answers, layout, exam_version_id, policy, ...view } = a;
  const p = parse<ExamPolicy>(policy, null as any);
  return { ...view, passed: !!a.passed, passPct: p.passPct, delayHours: p.resultDelayHours, serverTime: c.deps.clock.now(), review: reviewOf(a, parse<VQ[]>(ver.questions, [])) };
}

/** Sends one result now instead of waiting. Leaving it alone keeps the automatic time. */
export async function releaseNow(c: Ctx, id: string) {
  const now = c.deps.clock.now();
  const r = await c.deps.db.run("UPDATE exam_attempts SET result_available_at = ?, released_by = ? WHERE id = ? AND status = 'submitted' AND published_at IS NULL", [now, c.admin!.id, id]);
  if (!r.changes) {
    if (!(await c.deps.db.get("SELECT 1 FROM exam_attempts WHERE id = ? AND status = 'submitted'", [id]))) throw notFound('attempt_not_found');
    return { ok: true, alreadySent: true };
  }
  await publishResult(c.deps, id);
  await c.deps.db.batch([auditStmt(c, 'exam.release_now', 'attempt', id)]);
  return { ok: true, alreadySent: false };
}

/** Student-facing result; returns nothing until published (no early leak via status or certificate). */
export async function resultView(c: Ctx, id: string) {
  const a = await loadOwnAttempt(c, id);
  if (!a.published_at) return { published: false };
  const policy = parse<ExamPolicy>(a.policy, null as any);
  const base = { published: true, attemptNo: a.attempt_no, correct: a.correct_count, total: parse<any[]>(a.layout, []).length, scorePct: a.score_pct, passed: !!a.passed };
  const ver = await c.deps.db.get<any>('SELECT questions FROM exam_versions WHERE id = ?', [a.exam_version_id]);
  const review = reviewOf(a, parse<VQ[]>(ver.questions, []));
  if (a.passed) {
    const cert = await c.deps.db.get<any>("SELECT code FROM certificates WHERE attempt_id = ? AND status = 'valid'", [id]);
    return { ...base, review, certificateCode: cert?.code ?? null };
  }
  const state = await examState(c.deps, c.user!.id, a.course_id);
  return { ...base, finalFail: a.attempt_no >= policy.attempts, canRetake: state.state === 'failed_can_retake', review };
}

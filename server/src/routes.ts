// All HTTP routes. Student API: /api/v1/*, admin API: /api/v1/admin/* (server-side permissions),
// public: /verify/:code page + /api/v1/public/*, media: /media/*.
import type { Ctx } from './context.ts';
import { Router, json, readJson, bad } from './lib/http.ts';
import * as auth from './services/auth.ts';
import * as cat from './services/catalog.ts';
import * as orders from './services/orders.ts';
import * as progress from './services/progress.ts';
import * as exam from './services/exam.ts';
import * as certs from './services/certificates.ts';
import * as farouq from './services/farouq.ts';
import * as notify from './services/notify.ts';
import * as support from './services/support.ts';
import * as account from './services/account.ts';
import * as config from './services/config.ts';
import * as ac from './services/admin_catalog.ts';
import * as ops from './services/admin_ops.ts';
import * as push from './services/push.ts';
import * as uploads from './services/uploads.ts';
import * as tools from './services/tools.ts';
import { live } from './services/live.ts';
import { prepareImage, serveImage } from './services/images.ts';
import { runDueJobs } from './services/jobs.ts';
import { servePrivate } from './services/files.ts';
import { verifyPage } from './verify_page.ts';
import { listMethods } from './services/admin_ops.ts';

const EXAM_RULES = ['resultDelayHours', 'certDelayHours', 'passPct', 'attempts'];

export function buildRouter(opts: { storageRoot: string; backup?: () => Promise<{ file: string; size: number }>; listBackups?: () => unknown[] }) {
  const r = new Router<Ctx>();
  const U = (h: (c: Ctx) => unknown) => async (c: Ctx) => { await auth.authUser(c); return h(c); };
  const OptU = (h: (c: Ctx) => unknown) => async (c: Ctx) => { await auth.authUser(c, false); return h(c); };
  const A = (perm: string, h: (c: Ctx) => unknown) => async (c: Ctx) => { await auth.authAdmin(c); auth.requirePerm(c, perm); return h(c); };
  const body = (c: Ctx) => readJson(c.req);

  // ── Health & public ──
  r.get('/api/v1/health', (c) => ({ ok: true, time: c.deps.clock.now() }));
  r.get('/api/v1/catalog', async (c) => {
    const { etag, body } = await cat.catalog(c);
    if (c.req.headers.get('if-none-match') === etag) return new Response(null, { status: 304, headers: { etag } });
    return json(body, 200, { etag, 'cache-control': 'no-cache' });
  });
  r.get('/api/v1/courses/:id', OptU((c) => cat.courseDetail(c, c.params.id)));
  r.get('/api/v1/payment-methods', async (c) => ({ items: await listMethods(c, true) }));
  r.post('/api/v1/quote', OptU(async (c) => orders.quote(c, await body(c), c.user?.id ?? null)));
  r.get('/api/v1/public/certificates/:code', (c) => certs.publicVerify(c.deps, c.params.code.toUpperCase()));
  r.get('/verify/:code', async (c) => verifyPage(await certs.publicVerify(c.deps, c.params.code.toUpperCase()), c.params.code));
  r.get('/media/p/:id', (c) => serveImage(c, c.params.id, opts.storageRoot));
  r.get('/api/v1/files/:id', async (c) => {
    if ((c.req.headers.get('x-admin') ?? '') === '1') await auth.authAdmin(c); else await auth.authUser(c);
    return servePrivate(c, c.params.id);
  });
  r.get('/api/v1/stream/:token', (c) => cat.stream(c, c.params.token));

  r.get('/api/v1/live', OptU((c) => live(c)));
  r.get('/api/v1/tools/:id', OptU((c) => tools.toolDetail(c, c.params.id)));
  r.post('/api/v1/tools/activate', async (c) => tools.activate(c, await body(c)));

  // ── Student auth ──
  r.post('/api/v1/auth/register', async (c) => auth.register(c, await body(c)));
  r.post('/api/v1/auth/verify-email', async (c) => auth.verifyEmail(c, await body(c)));
  r.post('/api/v1/auth/resend-code', async (c) => auth.resendCode(c, await body(c)));
  r.post('/api/v1/auth/login', async (c) => auth.login(c, await body(c)));
  r.post('/api/v1/auth/google', async (c) => auth.google(c, await body(c)));
  r.post('/api/v1/auth/forgot', async (c) => auth.forgot(c, await body(c)));
  r.post('/api/v1/auth/reset', async (c) => auth.resetPassword(c, await body(c)));
  r.post('/api/v1/auth/logout', U((c) => auth.logout(c)));
  r.post('/api/v1/auth/device-request', async (c) => auth.requestDeviceChange(c, await body(c)));
  r.post('/api/v1/auth/transfer', async (c) => auth.requestTransfer(c, await body(c)));
  r.post('/api/v1/auth/transfer/status', async (c) => auth.transferStatus(c, await body(c)));
  r.get('/api/v1/auth/config', async (c) => {
    const g = await c.deps.db.get<{ value: string }>("SELECT value FROM settings WHERE key = 'google'");
    const gv = g ? JSON.parse(g.value) : null;
    return { googleEnabled: !!gv?.enabled, googleServerClientId: gv?.serverClientId ?? null, emailVerification: await auth.emailVerificationRequired(c) };
  });

  // ── Student: me, learning, orders ──
  r.get('/api/v1/me/home', U((c) => cat.meHome(c)));
  r.post('/api/v1/me/device', U(async (c) => auth.syncDevice(c, await body(c))));
  r.get('/api/v1/me/transfer', U((c) => auth.myTransfer(c)));
  r.post('/api/v1/me/transfer/:id', U(async (c) => auth.decideMyTransfer(c, c.params.id, (await body(c)).approve === true)));
  r.patch('/api/v1/me', U(async (c) => account.updateMe(c, await body(c))));
  r.post('/api/v1/me/avatar', U((c) => account.uploadAvatar(c)));
  r.post('/api/v1/me/name-request', U(async (c) => account.requestNameChange(c, await body(c))));
  r.post('/api/v1/courses/:id/reviews', U(async (c) => account.writeReview(c, c.params.id, await body(c))));
  r.get('/api/v1/learn/:courseId', U((c) => cat.learn(c, c.params.courseId)));
  r.post('/api/v1/lessons/:id/play', U((c) => cat.play(c, c.params.id)));
  r.post('/api/v1/lessons/:id/download', U((c) => cat.download(c, c.params.id)));
  r.post('/api/v1/me/push-token', U(async (c) => push.registerToken(c, await body(c))));
  r.post('/api/v1/lessons/:id/save', U(async (c) => progress.toggleSaved(c, c.params.id, (await body(c)).saved !== false)));
  r.post('/api/v1/progress/sync', U(async (c) => progress.sync(c, await body(c))));
  r.get('/api/v1/attachments/:id', U((c) => cat.attachment(c, c.params.id)));
  r.post('/api/v1/orders', U(async (c) => orders.createOrder(c, await body(c))));
  r.get('/api/v1/orders/:id', U(async (c) => { if (tools.isToolOrder(c.params.id)) return tools.ownToolOrder(c, c.params.id); await orders.ensureOwnOrder(c, c.params.id); return { order: await orders.orderView(c.deps, c.params.id) }; }));
  r.post('/api/v1/orders/:id/receipt', U((c) => (tools.isToolOrder(c.params.id) ? tools.toolReceipt : orders.uploadReceipt)(c, c.params.id)));

  // ── Store ──
  r.post('/api/v1/tools/:id/orders', U(async (c) => tools.createToolOrder(c, c.params.id, await body(c))));
  r.get('/api/v1/me/tools', U((c) => tools.myTools(c)));
  r.get('/api/v1/me/tools/:id/file', U((c) => tools.downloadCopy(c, c.params.id)));
  r.post('/api/v1/me/tools/:id/code', U((c) => tools.usageCode(c, c.params.id)));
  r.post('/api/v1/me/tools/:id/request', U(async (c) => tools.requestTool(c, c.params.id, await body(c))));
  r.post('/api/v1/me/tools/:id/members', U(async (c) => tools.addMember(c, c.params.id, await body(c))));

  // ── Exam & certificates ──
  r.get('/api/v1/exam/:courseId', U((c) => exam.examState(c.deps, c.user!.id, c.params.courseId)));
  r.post('/api/v1/exam/:courseId/start', U(async (c) => exam.startExam(c, c.params.courseId, await body(c))));
  r.get('/api/v1/attempts/:id', U((c) => exam.attemptView(c.deps, c.params.id, c.user!.id)));
  r.put('/api/v1/attempts/:id/answers', U(async (c) => exam.saveAnswers(c, c.params.id, await body(c))));
  r.post('/api/v1/attempts/:id/submit', U(async (c) => exam.submit(c, c.params.id, await body(c))));
  r.get('/api/v1/attempts/:id/result', U((c) => exam.resultView(c, c.params.id)));
  r.get('/api/v1/certificates', U((c) => certs.myCertificates(c)));
  r.get('/api/v1/certificates/:code', U((c) => certs.certificateDetail(c, c.params.code)));

  // ── Farouq ──
  r.get('/api/v1/farouq/:courseId/status', U((c) => farouq.status(c, c.params.courseId)));
  r.get('/api/v1/farouq/:courseId/messages', U((c) => farouq.messages(c, c.params.courseId)));
  r.post('/api/v1/farouq/:courseId/messages', U(async (c) => farouq.send(c, c.params.courseId, await body(c))));
  r.post('/api/v1/farouq/:courseId/attachments', U((c) => farouq.attach(c, c.params.courseId)));
  r.delete('/api/v1/farouq/:courseId/memory', U((c) => farouq.deleteMemory(c, c.params.courseId)));
  r.delete('/api/v1/farouq/:courseId/messages', U((c) => farouq.deleteHistory(c, c.params.courseId)));
  r.post('/api/v1/farouq/:courseId/messages/:id/pin', U(async (c) => farouq.pin(c, c.params.courseId, c.params.id, (await body(c)).pinned !== false)));

  // ── Notifications & support ──
  r.get('/api/v1/notifications', U((c) => notify.listForUser(c)));
  r.post('/api/v1/notifications/read', U(async (c) => { const b = await body(c); return notify.markRead(c, b.all ? 'all' : Array.isArray(b.ids) ? b.ids : []); }));
  r.get('/api/v1/support', U((c) => support.myThread(c)));
  r.post('/api/v1/support', U((c) => support.userSend(c)));
  r.post('/api/v1/support/guest', async (c) => support.guestStart(c, await body(c)));
  r.get('/api/v1/support/guest', (c) => support.guestMessages(c));
  r.post('/api/v1/support/guest/messages', async (c) => support.guestSend(c, await body(c)));

  // ══════════ Admin ══════════
  r.post('/api/v1/admin/auth/login', async (c) => auth.adminLogin(c, await body(c)));
  r.post('/api/v1/admin/auth/logout', A('*self', async (c) => { await c.deps.db.run('UPDATE admin_sessions SET revoked_at = ? WHERE token_hash = ?', [c.deps.clock.now(), c.admin!.tokenHash]); return { ok: true }; }));
  r.post('/api/v1/admin/auth/password', A('*self', async (c) => auth.adminChangePassword(c, await body(c))));
  r.get('/api/v1/admin/me', A('*self', (c) => ({ admin: { id: c.admin!.id, username: c.admin!.username, displayName: c.admin!.displayName, role: c.admin!.role } })));
  r.get('/api/v1/admin/dashboard', A('dashboard', (c) => ops.dashboard(c)));
  r.post('/api/v1/admin/push-token', A('*self', async (c) => push.registerToken(c, await body(c))));
  r.get('/api/v1/admin/push', A('settings', (c) => push.pushStatus(c)));
  r.post('/api/v1/admin/push/test', A('settings', (c) => push.testPush(c)));
  r.post('/api/v1/admin/firebase-file', A('settings', async (c) => { const out = await push.installFirebaseFile(c, await body(c)); await ops.noteFirebase(c, out.kind); return out; }));
  r.get('/api/v1/admin/live', A('*self', (c) => live(c)));
  r.get('/api/v1/admin/badges', A('*self', (c) => ops.badges(c)));
  r.get('/api/v1/admin/feed', A('*self', (c) => ops.adminFeed(c)));

  // Catalog
  r.get('/api/v1/admin/categories', A('courses', (c) => ac.listCategories(c)));
  r.post('/api/v1/admin/categories', A('courses', async (c) => ac.saveCategory(c, null, await body(c))));
  r.put('/api/v1/admin/categories/:id', A('courses', async (c) => ac.saveCategory(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/instructors', A('courses', (c) => ac.listInstructors(c)));
  r.post('/api/v1/admin/instructors', A('courses', async (c) => ac.saveInstructor(c, null, await body(c))));
  r.put('/api/v1/admin/instructors/:id', A('courses', async (c) => ac.saveInstructor(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/courses', A('courses', (c) => ac.listCourses(c)));
  r.post('/api/v1/admin/courses', A('courses', async (c) => ac.saveCourse(c, null, await body(c))));
  r.get('/api/v1/admin/courses/:id', A('courses', (c) => ac.getCourse(c, c.params.id)));
  r.put('/api/v1/admin/courses/:id', A('courses', async (c) => ac.saveCourse(c, c.params.id, await body(c))));
  r.put('/api/v1/admin/courses/:id/prices', A('courses', async (c) => ac.setPrices(c, c.params.id, await body(c))));
  r.put('/api/v1/admin/courses/:id/status', A('courses', async (c) => ac.setStatus(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/courses/:id/beneficiaries', A('courses', async (c) => ac.adjustBeneficiaries(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/courses/:id/preview', A('courses', (c) => ac.preview(c, c.params.id)));
  r.get('/api/v1/admin/courses/:id/reviews', A('courses', (c) => ac.listReviews(c, c.params.id)));
  r.get('/api/v1/admin/reviews', A('courses', (c) => ac.listReviews(c, null)));
  r.delete('/api/v1/admin/reviews/:id', A('courses', (c) => ac.deleteReview(c, c.params.id)));
  r.put('/api/v1/admin/reviews/:id', A('courses', async (c) => ac.moderateReview(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/courses/:id/sections', A('courses', async (c) => ac.saveSection(c, c.params.id, null, await body(c))));
  r.put('/api/v1/admin/courses/:id/sections/:sid', A('courses', async (c) => ac.saveSection(c, c.params.id, c.params.sid, await body(c))));
  r.post('/api/v1/admin/courses/:id/lessons', A('courses', async (c) => ac.saveLesson(c, c.params.id, null, await body(c))));
  r.put('/api/v1/admin/courses/:id/lessons/:lid', A('courses', async (c) => ac.saveLesson(c, c.params.id, c.params.lid, await body(c))));
  r.get('/api/v1/admin/lessons/:id/impact', A('courses', (c) => ac.videoImpact(c, c.params.id)));
  r.post('/api/v1/admin/lessons/:id/uploads', A('courses', async (c) => uploads.begin(c, c.params.id, await body(c), opts.storageRoot)));
  r.get('/api/v1/admin/uploads-session/:id', A('courses', (c) => uploads.status(c, c.params.id)));
  r.put('/api/v1/admin/uploads-session/:id/:idx', A('courses', (c) => uploads.putChunk(c, c.params.id, Number(c.params.idx), opts.storageRoot)));
  r.post('/api/v1/admin/uploads-session/:id/finish', A('courses', (c) => uploads.finish(c, c.params.id, opts.storageRoot)));
  r.delete('/api/v1/admin/uploads-session/:id', A('courses', (c) => uploads.cancel(c, c.params.id, opts.storageRoot)));
  r.post('/api/v1/admin/lessons/:id/analyse', A('courses', (c) => ac.analyseAgain(c, c.params.id)));
  r.put('/api/v1/admin/lessons/:id/farouq', A('courses', async (c) => ac.setFarouq(c, c.params.id, (await body(c)).on === true)));
  r.get('/api/v1/admin/lessons/:id/knowledge', A('courses', (c) => ac.lessonKnowledge(c, c.params.id)));
  r.put('/api/v1/admin/lessons/:id/tools', A('courses', async (c) => ac.setLessonTools(c, c.params.id, (await body(c)).ids)));
  r.put('/api/v1/admin/lessons/:id/video', A('courses', (c) => ac.uploadVideo(c, c.params.id, opts.storageRoot)));
  r.put('/api/v1/admin/lessons/:id/video-url', A('courses', async (c) => ac.setVideoUrl(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/lessons/:id/attachments', A('courses', (c) => ac.addAttachment(c, c.params.id)));
  r.put('/api/v1/admin/attachments/:id', A('courses', async (c) => ac.setAttachmentDownload(c, c.params.id, (await body(c)).allowDownload === true)));
  r.get('/api/v1/admin/attachments/:id', A('courses', (c) => cat.attachment(c, c.params.id)));
  for (const t of ['categories', 'instructors', 'courses', 'sections', 'lessons', 'attachments', 'banners', 'payment_methods', 'tools'] as const) {
    r.post(`/api/v1/admin/${t}/:id/delete`, A('courses', (c) => ac.setDeleted(c, t, c.params.id, true)));
    r.post(`/api/v1/admin/${t}/:id/restore`, A('courses', (c) => ac.setDeleted(c, t, c.params.id, false)));
  }
  for (const t of ['categories', 'courses', 'sections', 'lessons', 'banners', 'payment_methods', 'attachments', 'tools'] as const) {
    r.post(`/api/v1/admin/reorder/${t}`, A('courses', async (c) => ac.reorder(c, t, (await body(c)).ids)));
  }
  r.post('/api/v1/admin/uploads/:kind', A('*self', (c) => {
    const k = c.params.kind as any;
    if (!['cover', 'thumb', 'banner', 'farouq', 'instructor', 'cert_template', 'brand', 'notification'].includes(k)) throw bad('kind_invalid');
    return ac.uploadImage(c, k).then((f) => { void prepareImage(c, f.fileId, opts.storageRoot).catch(() => {}); return f; });
  }));

  // Store
  r.get('/api/v1/admin/tools', A('courses', (c) => tools.adminTools(c)));
  r.post('/api/v1/admin/tools', A('courses', async (c) => tools.saveTool(c, null, await body(c))));
  r.get('/api/v1/admin/tools/:id', A('courses', (c) => tools.adminTool(c, c.params.id)));
  r.put('/api/v1/admin/tools/:id', A('courses', async (c) => tools.saveTool(c, c.params.id, await body(c))));
  r.put('/api/v1/admin/tools/:id/prices', A('courses', async (c) => tools.setToolPrices(c, c.params.id, await body(c))));
  r.put('/api/v1/admin/tools/:id/status', A('courses', async (c) => tools.setToolStatus(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/tools/:id/uploads', A('courses', async (c) => { const b = await body(c); return uploads.begin(c, c.params.id, b, opts.storageRoot, b.target === 'demo' ? 'tool_demo' : 'tool_file'); }));
  r.delete('/api/v1/admin/tools/:id/demo', A('courses', (c) => tools.setDemo(c, c.params.id, null)));
  r.delete('/api/v1/admin/tool-files/:id', A('courses', (c) => tools.deleteToolFile(c, c.params.id)));
  r.post('/api/v1/admin/tool-licenses/:id', A('orders', async (c) => tools.setLicense(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/requests/tools', A('orders', (c) => tools.toolRequests(c)));
  r.post('/api/v1/admin/requests/tools/:id', A('orders', async (c) => tools.decideToolRequest(c, c.params.id, await body(c))));

  // Orders & requests
  r.get('/api/v1/admin/orders', A('orders', (c) => ops.listOrders(c)));
  r.get('/api/v1/admin/orders/:id', A('orders', (c) => (tools.isToolOrder(c.params.id) ? tools.toolOrderForAdmin : ops.getOrder)(c, c.params.id)));
  r.post('/api/v1/admin/orders/:id/approve', A('orders', async (c) => (tools.isToolOrder(c.params.id) ? tools.approveToolOrder(c, c.params.id, await body(c)) : orders.approveOrder(c, c.params.id))));
  r.post('/api/v1/admin/orders/:id/reject', A('orders', async (c) => (tools.isToolOrder(c.params.id) ? tools.rejectToolOrder : orders.rejectOrder)(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/orders/:id/reupload', A('orders', async (c) => (tools.isToolOrder(c.params.id) ? tools.reuploadToolOrder : orders.requestReupload)(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/requests/devices', A('students', (c) => ops.deviceRequests(c)));
  r.post('/api/v1/admin/requests/devices/:id', A('students', async (c) => { const b = await body(c); return auth.decideDeviceRequest(c, c.params.id, b.approve === true, typeof b.note === 'string' ? b.note.slice(0, 300) : null); }));
  r.get('/api/v1/admin/requests/names', A('students', (c) => ops.nameRequests(c)));
  r.post('/api/v1/admin/requests/names/:id', A('students', async (c) => ops.decideNameRequest(c, c.params.id, await body(c))));

  // Students
  r.get('/api/v1/admin/students', A('students', (c) => ops.listStudents(c)));
  r.get('/api/v1/admin/students/:id', A('students', (c) => ops.studentProfile(c, c.params.id)));
  r.patch('/api/v1/admin/students/:id', A('students', async (c) => ops.updateStudent(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/students/:id/ban', A('students', async (c) => ops.banStudent(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/students/:id/notify', A('students', async (c) => ops.messageStudent(c, c.params.id, await body(c))));
  r.post('/api/v1/admin/students/:id/unbind-device', A('students', (c) => auth.unbindDevice(c, c.params.id)));
  r.post('/api/v1/admin/grants', A('orders', async (c) => orders.grant(c, await body(c))));
  r.post('/api/v1/admin/students/:id/subscriptions/:courseId/extend', A('orders', async (c) => orders.extendSubscription(c, c.params.id, c.params.courseId, await body(c))));
  r.post('/api/v1/admin/students/:id/subscriptions/:courseId/suspend', A('orders', async (c) => orders.suspendSubscription(c, c.params.id, c.params.courseId, await body(c))));

  // Coupons, payment methods, banners
  r.get('/api/v1/admin/coupons', A('finance', (c) => ops.listCoupons(c)));
  r.post('/api/v1/admin/coupons', A('finance', async (c) => ops.saveCoupon(c, null, await body(c))));
  r.put('/api/v1/admin/coupons/:id', A('finance', async (c) => ops.saveCoupon(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/payment-methods', A('finance', async (c) => ({ items: await ops.listMethods(c) })));
  r.post('/api/v1/admin/payment-methods', A('finance', async (c) => ops.saveMethod(c, null, await body(c))));
  r.put('/api/v1/admin/payment-methods/:id', A('finance', async (c) => ops.saveMethod(c, c.params.id, await body(c))));
  r.get('/api/v1/admin/banners', A('content', (c) => ops.listBanners(c)));
  r.post('/api/v1/admin/banners', A('content', async (c) => ops.saveBanner(c, null, await body(c))));
  r.put('/api/v1/admin/banners/:id', A('content', async (c) => ops.saveBanner(c, c.params.id, await body(c))));

  // Exam bank & certificates
  r.get('/api/v1/admin/courses/:id/exam', A('exams', async (c) => ({
    status: await exam.bankStatus(c.deps, c.params.id),
    questions: (await c.deps.db.all<any>('SELECT * FROM exam_questions WHERE course_id = ? AND deleted_at IS NULL ORDER BY sort, created_at', [c.params.id]))
      .map((q) => ({ id: q.id, kind: q.kind, textAr: q.text_ar, textEn: q.text_en, choices: JSON.parse(q.choices), correct: q.correct_choice, sort: q.sort })),
  })));
  r.post('/api/v1/admin/courses/:id/exam/questions', A('exams', async (c) => {
    const q = exam.validateQuestion(await body(c));
    const id = (await import('./lib/crypto.ts')).newId();
    const t = c.deps.clock.now();
    await c.deps.db.run('INSERT INTO exam_questions(id,course_id,kind,text_ar,text_en,choices,correct_choice,sort,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
      [id, c.params.id, q.kind, q.textAr, q.textEn, JSON.stringify(q.choices), q.correct, t, t, t]);
    return { id, status: await exam.bankStatus(c.deps, c.params.id) };
  }));
  r.put('/api/v1/admin/exam/questions/:qid', A('exams', async (c) => {
    const q = exam.validateQuestion(await body(c));
    const res = await c.deps.db.run('UPDATE exam_questions SET kind = ?, text_ar = ?, text_en = ?, choices = ?, correct_choice = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL',
      [q.kind, q.textAr, q.textEn, JSON.stringify(q.choices), q.correct, c.deps.clock.now(), c.params.qid]);
    if (!res.changes) throw bad('question_not_found');
    return { ok: true };
  }));
  r.delete('/api/v1/admin/exam/questions/:qid', A('exams', async (c) => { await c.deps.db.run('UPDATE exam_questions SET deleted_at = ? WHERE id = ?', [c.deps.clock.now(), c.params.qid]); return { ok: true }; }));
  r.post('/api/v1/admin/courses/:id/exam/publish', A('exams', (c) => exam.publishExam(c, c.params.id)));
  r.get('/api/v1/admin/exam-settings', A('exams', async (c) => { const r2 = await config.rules(c.deps); return Object.fromEntries(EXAM_RULES.map((k) => [k, r2[`exam.${k}`]])); }));
  r.put('/api/v1/admin/exam-settings', A('exams', async (c) => { const b = await body(c); return config.patchRules(c, Object.fromEntries(EXAM_RULES.filter((k) => b[k] !== undefined).map((k) => [`exam.${k}`, Number(b[k])]))); }));
  r.get('/api/v1/admin/exams', A('exams', (c) => exam.listAttempts(c)));
  r.get('/api/v1/admin/exams/:id', A('exams', (c) => exam.attemptForAdmin(c, c.params.id)));
  r.post('/api/v1/admin/exams/:id/release', A('exams', (c) => exam.releaseNow(c, c.params.id)));
  r.get('/api/v1/admin/certificates', A('certificates', async (c) => {
    const q = (c.url.searchParams.get('q') ?? '').trim();
    return c.deps.db.all("SELECT code, serial, holder_name AS holder, course_title_ar AS course, score_pct AS scorePct, original_score_pct AS originalScorePct, status, revoke_reason AS revokeReason, issued_at AS issuedAt, user_id AS userId FROM certificates WHERE (? = '' OR holder_name LIKE ? OR serial LIKE ? OR code = ?) ORDER BY issued_at DESC LIMIT 300", [q, `%${q}%`, `%${q}%`, q.toUpperCase()]);
  }));
  r.get('/api/v1/admin/certificate-students', A('certificates', (c) => certs.passedStudents(c)));
  r.post('/api/v1/admin/certificate-students/:attempt/issue', A('certificates', async (c) => certs.issueNow(c, c.params.attempt, await body(c))));
  r.post('/api/v1/admin/certificate-design', A('certificates', (c) => uploads.certificateDesign(c)));
  r.post('/api/v1/admin/certificates/:code/revoke', A('certificates', async (c) => certs.revoke(c, c.params.code, await body(c))));
  r.post('/api/v1/admin/certificates/:code/reissue', A('certificates', async (c) => certs.reissue(c, c.params.code, await body(c))));
  r.get('/api/v1/admin/cert-templates/:scope', A('certificates', async (c) => certs.templateFor(c.deps, c.params.scope)));
  r.put('/api/v1/admin/cert-templates/:scope', A('certificates', async (c) => certs.saveTemplate(c, c.params.scope, await body(c))));

  // Notifications & support
  r.post('/api/v1/admin/broadcasts/preview', A('notifications', async (c) => notify.previewAudience(c, notify.parseAudience((await body(c)).audience))));
  r.post('/api/v1/admin/broadcasts', A('notifications', async (c) => { const out = await notify.createBroadcast(c, await body(c)); await runDueJobs(c.deps); return out; }));
  r.get('/api/v1/admin/broadcasts', A('notifications', (c) => c.deps.db.all('SELECT id, title, body, link, audience, scheduled_at AS scheduledAt, status, sent_count AS sentCount, created_at AS createdAt, sent_at AS sentAt FROM broadcasts ORDER BY created_at DESC LIMIT 100')));
  r.post('/api/v1/admin/broadcasts/:id/cancel', A('notifications', (c) => notify.cancelBroadcast(c, c.params.id)));
  r.get('/api/v1/admin/auto-messages', A('notifications', (c) => notify.listAuto(c)));
  r.post('/api/v1/admin/auto-messages', A('notifications', async (c) => notify.saveAuto(c, null, await body(c))));
  r.put('/api/v1/admin/auto-messages/:id', A('notifications', async (c) => notify.saveAuto(c, c.params.id, await body(c))));
  r.delete('/api/v1/admin/auto-messages/:id', A('notifications', (c) => notify.deleteAuto(c, c.params.id)));
  r.get('/api/v1/admin/support', A('support', (c) => support.inbox(c)));
  r.get('/api/v1/admin/support/:id', A('support', (c) => support.adminThread(c, c.params.id)));
  r.post('/api/v1/admin/support/:id', A('support', (c) => support.adminReply(c, c.params.id)));
  r.post('/api/v1/admin/support/:id/close', A('support', async (c) => support.closeThread(c, c.params.id, (await body(c)).closed !== false)));

  // Control centre
  r.get('/api/v1/admin/control/catalog', A('control', (c) => config.loadCatalog(c.deps.cfg.catalogPath)));
  r.get('/api/v1/admin/control/draft', A('control', (c) => config.getDraft(c)));
  r.put('/api/v1/admin/control/draft', A('control', async (c) => { const b = await body(c); return config.saveDraft(c, b.data ?? {}, Number(b.revision ?? 0)); }));
  r.post('/api/v1/admin/control/validate', A('control', async (c) => ({ errors: config.validateDoc(config.loadCatalog(c.deps.cfg.catalogPath), (await body(c)).data ?? {}) })));
  r.post('/api/v1/admin/control/diff', A('control', async (c) => { const d = await config.getDraft(c); const pub = await config.publishedConfig(c.deps); return { changes: config.diffDocs(pub.doc, d.data), publishedVersion: pub.version }; }));
  r.post('/api/v1/admin/control/publish', A('control', async (c) => { const b = await body(c); return config.publishDraft(c, Number(b.revision), b.publishAt ? Number(b.publishAt) : null, b.note ?? null); }));
  r.get('/api/v1/admin/control/versions', A('control', (c) => config.versions(c)));
  r.post('/api/v1/admin/control/versions/:v/rollback', A('control', (c) => config.rollback(c, Number(c.params.v))));
  r.post('/api/v1/admin/control/versions/:v/cancel', A('control', (c) => config.cancelScheduled(c, Number(c.params.v))));

  // Finance, settings, audit, admins, system
  r.get('/api/v1/admin/finance', A('finance', (c) => ops.finance(c)));
  r.get('/api/v1/admin/finance/ledger.csv', A('finance', (c) => ops.ledgerCsv(c)));
  r.post('/api/v1/admin/finance/expenses', A('finance', async (c) => ops.addExpense(c, await body(c))));
  r.get('/api/v1/admin/settings/:key', A('settings', (c) => ops.getSettings(c, c.params.key)));
  r.put('/api/v1/admin/settings/:key', A('settings', async (c) => ops.putSettings(c, c.params.key, await body(c))));
  r.get('/api/v1/admin/farouq/usage', A('farouq', (c) => farouq.usageReport(c.deps, c.deps.clock.now() - 30 * 86_400_000)));
  r.get('/api/v1/admin/mail-outbox', A('settings', (c) => ops.mailOutbox(c)));
  r.get('/api/v1/admin/audit', A('audit', (c) => ops.auditLog(c)));
  r.get('/api/v1/admin/admins', A('settings', (c) => ops.listAdmins(c)));
  r.post('/api/v1/admin/admins', A('settings', async (c) => ops.addAdmin(c, await body(c))));
  r.post('/api/v1/admin/system/backup', A('settings', async () => { if (!opts.backup) throw bad('backup_unavailable'); return opts.backup(); }));
  r.get('/api/v1/admin/system/backups', A('settings', () => opts.listBackups?.() ?? []));
  return r;
}

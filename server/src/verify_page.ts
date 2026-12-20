// Public certificate verification page (QR target). Arabic-first, no personal contact data.
import { flameSvg } from './brand.ts';

const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));

export function verifyPage(r: any, code: string): Response {
  const date = r.issuedAt ? new Intl.DateTimeFormat('ar', { dateStyle: 'long', numberingSystem: 'latn' } as any).format(new Date(r.issuedAt)) : '';
  let body: string;
  if (r.status === 'valid') {
    body = `<div class="badge ok">✓ شهادة صالحة</div>
      <p class="lead">هذه الشهادة صادرة ومعتمدة من مؤسسة شعلة التعليمية</p>
      <dl><dt>اسم صاحب الشهادة</dt><dd>${esc(r.holderName)}</dd><dt>الدورة</dt><dd>${esc(r.courseTitle.ar)}</dd>
      <dt>رقم الشهادة</dt><dd dir="ltr">${esc(r.serial)}</dd><dt>تاريخ الإصدار</dt><dd>${esc(date)}</dd><dt>الحالة</dt><dd>سارية</dd></dl>`;
  } else if (r.status === 'revoked') {
    body = `<div class="badge bad">⨯ شهادة ملغاة</div>
      <p class="lead">تم إلغاء هذه الشهادة ولم تعد معتمدة.</p>
      <dl><dt>رقم الشهادة</dt><dd dir="ltr">${esc(r.serial)}</dd><dt>الحالة</dt><dd>ملغاة</dd></dl>`;
  } else {
    body = `<div class="badge none">؟ غير موجودة</div><p class="lead">لم نعثر على شهادة بهذا الرمز: <b dir="ltr">${esc(code)}</b></p>`;
  }
  const html = `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>التحقق من الشهادة — مؤسسة شعلة التعليمية</title>
<style>
:root{--red:#A00102;--bg:#F1F2F6}*{box-sizing:border-box}body{margin:0;min-height:100vh;font-family:"Almarai","Segoe UI",Tahoma,sans-serif;background:var(--bg);color:#000;display:grid;place-items:center;padding:24px;overflow-x:hidden}
.glow{position:fixed;border-radius:50%;filter:blur(70px);opacity:.10;background:var(--red);pointer-events:none;animation:drift 18s ease-in-out infinite alternate}
.g1{width:340px;height:340px;top:-90px;right:-80px}.g2{width:260px;height:260px;bottom:-70px;left:-60px;animation-duration:24s}
@keyframes drift{to{transform:translate(30px,40px) scale(1.15)}}
@media (prefers-reduced-motion:reduce){.glow{animation:none}}
main{position:relative;width:min(520px,100%);background:rgba(255,255,255,.78);backdrop-filter:blur(14px);border:1px solid rgba(0,0,0,.06);border-radius:24px;padding:32px 28px;box-shadow:0 18px 50px rgba(0,0,0,.06);text-align:center}
h1{font-size:18px;margin:10px 0 22px;color:var(--red)}.badge{display:inline-block;padding:8px 16px;border-radius:999px;font-weight:700}
.ok{background:rgba(30,142,78,.12);color:#1E8E4E}.bad{background:rgba(0,0,0,.08);color:#333}.none{background:rgba(0,0,0,.06);color:#555}
.lead{font-size:16px;line-height:1.8;margin:16px 0}dl{display:grid;grid-template-columns:auto 1fr;gap:10px 16px;text-align:start;margin:18px 0 0}
dt{color:#666;font-size:14px}dd{margin:0;font-weight:700}footer{margin-top:24px;font-size:12px;color:#777}
</style></head><body><div class="glow g1"></div><div class="glow g2"></div><main>${flameSvg('#A00102', 64)}<h1>مؤسسة شعلة التعليمية</h1>${body}
<footer>صفحة التحقق الرسمية للشهادات</footer></main></body></html>`;
  return new Response(html, { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer' } });
}

// Remote control centre (spec §09.1): versioned, validated configuration for the student app.
// The catalog (contracts/ui_catalog.json) lists every editable element with defaults and bounds;
// published documents only hold overrides. Rules live here too — the single server source of truth.
import { readFileSync } from 'node:fs';
import type { Ctx, Deps } from '../context.ts';
import { bad, conflict, notFound } from '../lib/http.ts';
import { auditStmt, parse } from './audit.ts';

export interface Catalog {
  schemaVersion: number;
  texts: Record<string, { screen: string; ar: string; en: string; max: number }>;
  elements: { id: string; screen: string; type: string; canHide: boolean; action?: string; target?: string; label: { ar: string; en: string } }[];
  actions: string[];
  screens: { id: string; ar: string; en: string; editable: string[]; exceptions: string[] }[];
  rules: Record<string, { type: 'int' | 'intList'; default: number | number[]; min: number; max: number; ar: string; en: string }>;
  theme: Record<string, string | number | boolean>;
  fonts: string[];
}

export interface ConfigDoc {
  texts?: { ar?: Record<string, string>; en?: Record<string, string> };
  theme?: Record<string, string | number | boolean>;
  rules?: Record<string, number | number[]>;
  elements?: Record<string, { hidden?: boolean; label?: { ar?: string; en?: string }; action?: string; target?: string; icon?: string }>;
  homeOrder?: string[];
  policies?: Record<string, { ar: string; en: string }>;
  contact?: { whatsapp?: string; email?: string; supportHours?: string };
  maintenance?: { enabled: boolean; message?: { ar?: string; en?: string } };
  minVersion?: { student?: number; admin?: number };
  farouqPhoto?: string | null;
  pages?: Record<string, { title: { ar: string; en: string }; blocks: { kind: 'text' | 'image' | 'button'; ar?: string; en?: string; file?: string; action?: string; target?: string }[] }>;
}

let catalogCache: { path: string; cat: Catalog } | null = null;
export function loadCatalog(path: string): Catalog {
  if (catalogCache?.path === path) return catalogCache.cat;
  const cat = JSON.parse(readFileSync(path, 'utf8')) as Catalog;
  catalogCache = { path, cat };
  return cat;
}

const HEX = /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/;
const HOME_SECTIONS = ['home.banners', 'home.courses', 'home.tools'];

/** Rejects anything outside the catalog bounds, broken destinations, or removal of required exits. */
export function validateDoc(cat: Catalog, doc: ConfigDoc): string[] {
  const errs: string[] = [];
  for (const lang of ['ar', 'en'] as const) {
    for (const [k, v] of Object.entries(doc.texts?.[lang] ?? {})) {
      const def = cat.texts[k];
      if (!def) errs.push(`unknown text key ${k}`);
      else if (typeof v !== 'string' || v.trim() === '') errs.push(`empty text ${k}`);
      else if (v.length > def.max) errs.push(`text ${k} longer than ${def.max}`);
    }
  }
  for (const [k, v] of Object.entries(doc.theme ?? {})) {
    if (!(k in cat.theme)) { errs.push(`unknown theme token ${k}`); continue; }
    const def = cat.theme[k];
    if (typeof def === 'string' && def.startsWith('#') && (typeof v !== 'string' || !HEX.test(v))) errs.push(`theme ${k} must be a hex colour`);
    if (typeof def === 'number' && (typeof v !== 'number' || v < 0 || v > 10000)) errs.push(`theme ${k} out of range`);
    if (typeof def === 'boolean' && typeof v !== 'boolean') errs.push(`theme ${k} must be boolean`);
    if (k === 'fontFamily' && !cat.fonts.includes(String(v))) errs.push(`font ${v} is not bundled in the app`);
    if (k.endsWith('primary') && typeof v === 'string' && v.slice(0, 7).toUpperCase() !== '#A00102') errs.push('brand red #A00102 can only change opacity');
  }
  for (const [k, v] of Object.entries(doc.rules ?? {})) {
    const def = cat.rules[k];
    if (!def) { errs.push(`unknown rule ${k}`); continue; }
    const vals = def.type === 'intList' ? (Array.isArray(v) ? v : [NaN]) : [v as number];
    for (const n of vals) if (!Number.isInteger(n) || n < def.min || n > def.max) errs.push(`rule ${k} must be between ${def.min} and ${def.max}`);
  }
  const elIds = new Map(cat.elements.map((e) => [e.id, e]));
  for (const [id, o] of Object.entries(doc.elements ?? {})) {
    const def = elIds.get(id);
    if (!def) { errs.push(`unknown element ${id}`); continue; }
    if (o.hidden && !def.canHide) errs.push(`element ${id} cannot be hidden (required exit or content)`);
    if (o.action !== undefined && !cat.actions.includes(o.action)) errs.push(`element ${id}: unsupported action ${o.action}`);
    if (o.action === 'open_page' && o.target && !(o.target in (doc.pages ?? {})) && !['about', 'terms', 'privacy'].includes(o.target)) errs.push(`element ${id}: page ${o.target} does not exist`);
  }
  if (doc.homeOrder) {
    const set = new Set(doc.homeOrder);
    if (set.size !== doc.homeOrder.length || doc.homeOrder.some((s) => !HOME_SECTIONS.includes(s))) errs.push('homeOrder has unknown or duplicate sections');
    if (!set.has('home.courses')) errs.push('home must keep the courses section');
  }
  for (const [pid, p] of Object.entries(doc.pages ?? {})) {
    if (!/^[a-z0-9_]{2,32}$/.test(pid)) errs.push(`page id ${pid} invalid`);
    if (p.blocks.length > 60) errs.push(`page ${pid} too long`);
    for (const b of p.blocks) {
      if (b.kind === 'button' && b.action && !cat.actions.includes(b.action)) errs.push(`page ${pid}: unsupported action ${b.action}`);
      if (b.kind === 'button' && b.action === 'open_page' && b.target === pid) errs.push(`page ${pid}: button loops to itself`);
    }
  }
  if (doc.minVersion) for (const v of Object.values(doc.minVersion)) if (v !== undefined && (!Number.isInteger(v) || v < 1)) errs.push('minVersion must be a positive integer');
  return errs;
}

export function effectiveRules(cat: Catalog, doc: ConfigDoc | null): Record<string, any> {
  const out: Record<string, any> = {};
  for (const [k, d] of Object.entries(cat.rules)) out[k] = doc?.rules?.[k] ?? d.default;
  return out;
}

export async function publishedConfig(deps: Deps): Promise<{ version: number; doc: ConfigDoc }> {
  const row = await deps.db.get<{ version: number; data: string }>(
    `SELECT version, data FROM config_versions
     WHERE status = 'published' OR (status = 'scheduled' AND publish_at <= ?)
     ORDER BY version DESC LIMIT 1`, [deps.clock.now()]);
  return row ? { version: row.version, doc: parse<ConfigDoc>(row.data, {}) } : { version: 0, doc: {} };
}

export async function rules(deps: Deps) {
  const cat = loadCatalog(deps.cfg.catalogPath);
  const { doc } = await publishedConfig(deps);
  return effectiveRules(cat, doc);
}

// ── Draft / publish / rollback (admin) ──

export async function getDraft(c: Ctx) {
  const d = await c.deps.db.get<any>('SELECT * FROM config_draft WHERE id = 1');
  const pub = await publishedConfig(c.deps);
  if (!d) return { data: pub.doc, revision: 0, baseVersion: pub.version, updatedBy: null, updatedAt: null, publishedVersion: pub.version };
  return { data: parse(d.data, {}), revision: d.revision, baseVersion: d.base_version, updatedBy: d.updated_by, updatedAt: d.updated_at, publishedVersion: pub.version };
}

export async function saveDraft(c: Ctx, data: ConfigDoc, revision: number) {
  const cat = loadCatalog(c.deps.cfg.catalogPath);
  const errors = validateDoc(cat, data);
  const now = c.deps.clock.now();
  const cur = await c.deps.db.get<any>('SELECT revision FROM config_draft WHERE id = 1');
  if (!cur) {
    if (revision !== 0) throw conflict('draft_conflict', 'تم تعديل المسودة من مسؤول آخر');
    const pub = await publishedConfig(c.deps);
    await c.deps.db.run('INSERT INTO config_draft(id,data,base_version,revision,updated_by,updated_at) VALUES (1,?,?,1,?,?)',
      [JSON.stringify(data), pub.version, c.admin!.id, now]);
    return { revision: 1, errors };
  }
  // Optimistic concurrency: only succeeds when the admin edited the latest revision.
  const r = await c.deps.db.run('UPDATE config_draft SET data = ?, revision = revision + 1, updated_by = ?, updated_at = ? WHERE id = 1 AND revision = ?',
    [JSON.stringify(data), c.admin!.id, now, revision]);
  if (r.changes === 0) {
    const latest = await getDraft(c);
    throw conflict('draft_conflict', 'عدّل مسؤول آخر المسودة. راجع الفروق ثم احفظ من جديد', latest);
  }
  return { revision: revision + 1, errors };
}

export async function publishDraft(c: Ctx, revision: number, publishAt: number | null, note: string | null) {
  const d = await c.deps.db.get<any>('SELECT * FROM config_draft WHERE id = 1');
  if (!d) throw bad('no_draft', 'لا توجد مسودة للنشر');
  if (d.revision !== revision) throw conflict('draft_conflict', 'تغيّرت المسودة منذ آخر معاينة. راجعها قبل النشر');
  const cat = loadCatalog(c.deps.cfg.catalogPath);
  const doc = parse<ConfigDoc>(d.data, {});
  const errors = validateDoc(cat, doc);
  if (errors.length) throw bad('config_invalid', 'لا يمكن النشر: توجد إعدادات غير صالحة', errors);
  return insertVersion(c, d.data, publishAt, note ?? null, 'publish');
}

async function insertVersion(c: Ctx, data: string, publishAt: number | null, note: string | null, action: string) {
  const now = c.deps.clock.now();
  const max = await c.deps.db.get<{ v: number }>('SELECT COALESCE(MAX(version),0) v FROM config_versions');
  const version = (max?.v ?? 0) + 1;
  const scheduled = publishAt !== null && publishAt > now;
  await c.deps.db.batch([
    { sql: 'INSERT INTO config_versions(version,data,note,created_by,created_at,publish_at,published_at,status) VALUES (?,?,?,?,?,?,?,?)',
      params: [version, data, note, c.admin!.id, now, scheduled ? publishAt : null, scheduled ? null : now, scheduled ? 'scheduled' : 'published'] },
    { sql: 'UPDATE config_draft SET base_version = ? WHERE id = 1', params: [version] },
    auditStmt(c, `config.${action}`, 'config', String(version), { scheduled, publishAt, note }),
  ]);
  return { version, scheduled };
}

/** Changes a few rules at once from the short settings lists (no draft, no review screen). */
export async function patchRules(c: Ctx, patch: Record<string, number>) {
  const cat = loadCatalog(c.deps.cfg.catalogPath);
  const pub = await publishedConfig(c.deps);
  const doc = { ...pub.doc, rules: { ...pub.doc.rules, ...patch } };
  const errors = validateDoc(cat, doc);
  if (errors.length) throw bad('config_invalid', 'قيمة غير مسموحة', errors);
  await insertVersion(c, JSON.stringify(doc), null, 'settings', 'settings');
  const d = await c.deps.db.get<any>('SELECT data FROM config_draft WHERE id = 1');
  if (d) { const x = parse<ConfigDoc>(d.data, {}); await c.deps.db.run('UPDATE config_draft SET data = ?, revision = revision + 1 WHERE id = 1', [JSON.stringify({ ...x, rules: { ...x.rules, ...patch } })]); }
  return { ok: true };
}

export async function cancelScheduled(c: Ctx, version: number) {
  const r = await c.deps.db.run("UPDATE config_versions SET status = 'cancelled' WHERE version = ? AND status = 'scheduled' AND publish_at > ?", [version, c.deps.clock.now()]);
  if (!r.changes) throw notFound('not_scheduled', 'لا يوجد نشر مجدول بهذا الرقم');
  return { ok: true };
}

/** One-click rollback = publish a new version holding an old document (history stays intact). */
export async function rollback(c: Ctx, version: number) {
  const row = await c.deps.db.get<{ data: string }>("SELECT data FROM config_versions WHERE version = ? AND status != 'cancelled'", [version]);
  if (!row) throw notFound('version_not_found', 'النسخة غير موجودة');
  const res = await insertVersion(c, row.data, null, `rollback to v${version}`, 'rollback');
  await c.deps.db.run('UPDATE config_draft SET data = ?, revision = revision + 1, updated_by = ?, updated_at = ? WHERE id = 1', [row.data, c.admin!.id, c.deps.clock.now()]);
  return res;
}

export async function versions(c: Ctx) {
  return c.deps.db.all('SELECT version, note, created_by, created_at, publish_at, published_at, status FROM config_versions ORDER BY version DESC LIMIT 100');
}

/** Field-level diff between two documents, used by the publish review screen. */
export function diffDocs(a: unknown, b: unknown, path = ''): { path: string; from: unknown; to: unknown }[] {
  if (JSON.stringify(a) === JSON.stringify(b)) return [];
  const isObj = (x: unknown) => !!x && typeof x === 'object' && !Array.isArray(x);
  if ((isObj(a) || a === undefined) && (isObj(b) || b === undefined) && (isObj(a) || isObj(b))) {
    a = a ?? {}; b = b ?? {};
    const keys = new Set([...Object.keys(a as object), ...Object.keys(b as object)]);
    return [...keys].flatMap((k) => diffDocs((a as any)[k], (b as any)[k], path ? `${path}.${k}` : k));
  }
  return [{ path, from: a ?? null, to: b ?? null }];
}

// Small input validators (zero dependencies). Every handler validates before touching the database.
import { bad } from './http.ts';

export function str(v: unknown, field: string, opts: { min?: number; max?: number; optional?: boolean; trim?: boolean } = {}): string {
  if (v === undefined || v === null || v === '') {
    if (opts.optional) return '';
    throw bad('field_required', `الحقل مطلوب: ${field}`, { field });
  }
  if (typeof v !== 'string') throw bad('field_invalid', `قيمة غير صالحة: ${field}`, { field });
  const s = opts.trim === false ? v : v.trim();
  if (opts.min !== undefined && s.length < opts.min) throw bad('field_too_short', `القيمة قصيرة: ${field}`, { field, min: opts.min });
  if (s.length > (opts.max ?? 2000)) throw bad('field_too_long', `القيمة طويلة: ${field}`, { field, max: opts.max ?? 2000 });
  return s;
}

export function optStr(v: unknown, field: string, max = 2000): string | null {
  if (v === undefined || v === null || v === '') return null;
  return str(v, field, { max });
}

export function int(v: unknown, field: string, opts: { min?: number; max?: number; optional?: boolean } = {}): number {
  if (v === undefined || v === null || v === '') {
    if (opts.optional) return NaN;
    throw bad('field_required', `الحقل مطلوب: ${field}`, { field });
  }
  const n = typeof v === 'string' ? Number(v) : v;
  if (typeof n !== 'number' || !Number.isInteger(n)) throw bad('field_invalid', `رقم غير صالح: ${field}`, { field });
  if (opts.min !== undefined && n < opts.min) throw bad('field_out_of_range', `القيمة أقل من المسموح: ${field}`, { field, min: opts.min });
  if (opts.max !== undefined && n > opts.max) throw bad('field_out_of_range', `القيمة أكبر من المسموح: ${field}`, { field, max: opts.max });
  return n;
}

export function bool(v: unknown, def = false): boolean {
  if (v === undefined || v === null) return def;
  return v === true || v === 1 || v === '1' || v === 'true';
}

export function oneOf<T extends string>(v: unknown, field: string, allowed: readonly T[], def?: T): T {
  if ((v === undefined || v === null || v === '') && def !== undefined) return def;
  if (typeof v !== 'string' || !allowed.includes(v as T)) throw bad('field_invalid', `قيمة غير مسموحة: ${field}`, { field, allowed });
  return v as T;
}

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
export function email(v: unknown): string {
  const s = str(v, 'email', { max: 254 }).toLowerCase();
  if (!EMAIL_RE.test(s)) throw bad('email_invalid', 'البريد الإلكتروني غير صالح');
  return s;
}

export function password(v: unknown): string {
  const s = str(v, 'password', { min: 8, max: 128, trim: false });
  if (!/[A-Za-z\u0600-\u06FF]/.test(s) || !/\d/.test(s)) throw bad('password_weak', 'كلمة المرور يجب أن تحتوي على 8 أحرف على الأقل وتجمع بين الحروف والأرقام');
  return s;
}

/** A name needs at least two parts (first + family); three, four and more are welcome (owner, 21-12). */
export function nameComplete(s: string): boolean {
  return s.trim().split(/\s+/).filter((p) => p.length >= 2).length >= 2;
}

/** Name used on certificates (Arabic or Latin letters). */
export function fullName(v: unknown): string {
  const s = str(v, 'fullName', { max: 120 }).replace(/\s+/g, ' ');
  if (!nameComplete(s)) throw bad('name_two_parts', 'اكتب اسمك الثنائي على الأقل، كما سيظهر في الشهادة');
  return s;
}

export function phone(v: unknown): string {
  const s = str(v, 'whatsapp', { max: 20 }).replace(/[\s-]/g, '');
  if (!/^\d{6,15}$/.test(s)) throw bad('phone_invalid', 'رقم الواتساب غير صالح');
  return s;
}

export const CURRENCIES = ['YER', 'SAR', 'USD'] as const;
export type Currency = (typeof CURRENCIES)[number];

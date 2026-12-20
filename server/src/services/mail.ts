// Replaceable mail integration. Default "outbox" adapter stores messages for the admin to see
// (no real email is sent until the owner configures a provider — spec §01).
import type { Db } from '../db/db.ts';
import { newId } from '../lib/crypto.ts';

export interface MailMessage { to: string; subject: string; body: string }
export interface MailAdapter { name: string; send(m: MailMessage): Promise<void> }

export class OutboxMail implements MailAdapter {
  name = 'outbox';
  private db: Db; private now: () => number;
  constructor(db: Db, now: () => number) { this.db = db; this.now = now; }
  async send(m: MailMessage) {
    await this.db.run(
      'INSERT INTO mail_outbox(id,to_email,subject,body,provider,status,created_at) VALUES (?,?,?,?,?,?,?)',
      [newId(), m.to, m.subject, m.body, this.name, 'stored', this.now()],
    );
  }
}

/** HTTP mail provider (Resend-compatible API). Activated only when a key is saved in admin settings. */
export class HttpMail implements MailAdapter {
  name = 'http';
  private endpoint: string; private apiKey: string; private from: string; private fallback: OutboxMail;
  constructor(endpoint: string, apiKey: string, from: string, fallback: OutboxMail) { this.endpoint = endpoint; this.apiKey = apiKey; this.from = from; this.fallback = fallback; }
  async send(m: MailMessage) {
    const r = await fetch(this.endpoint, {
      method: 'POST',
      headers: { authorization: `Bearer ${this.apiKey}`, 'content-type': 'application/json' },
      body: JSON.stringify({ from: this.from, to: [m.to], subject: m.subject, text: m.body }),
    });
    if (!r.ok) {
      await this.fallback.send({ ...m, subject: `[delivery failed ${r.status}] ${m.subject}` });
    }
  }
}

/** Picks the configured provider at send time; falls back to the outbox. */
export class SettingsMail implements MailAdapter {
  name = 'settings';
  private outbox: OutboxMail;
  private db: Db;
  constructor(db: Db, now: () => number) { this.db = db; this.outbox = new OutboxMail(db, now); }
  async send(m: MailMessage) {
    const row = await this.db.get<{ value: string }>("SELECT value FROM settings WHERE key = 'mail'");
    const s = row ? JSON.parse(row.value) : null;
    if (s?.enabled && s.endpoint && s.apiKey && s.from) {
      try { await new HttpMail(s.endpoint, s.apiKey, s.from, this.outbox).send(m); return; } catch { /* fall through */ }
    }
    await this.outbox.send(m);
  }
}

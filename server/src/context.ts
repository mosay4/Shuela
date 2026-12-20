import type { Db } from './db/db.ts';
import type { Storage } from './lib/storage.ts';
import type { MailAdapter } from './services/mail.ts';
import type { AiProviderFactory } from './services/ai.ts';

export interface Clock { now(): number }
export const systemClock: Clock = { now: () => Date.now() };

/** Controllable clock for acceptance tests (spec §11: "server test clock"). */
export class TestClock implements Clock {
  t: number;
  constructor(t = Date.UTC(2027, 0, 1, 9, 0, 0)) { this.t = t; }
  now() { return this.t; }
  advance(ms: number) { this.t += ms; }
  set(t: number) { this.t = t; }
}

export interface ServerConfig {
  env: 'dev' | 'test' | 'prod';
  publicBaseUrl: string;          // used in QR verification links
  mediaSecret: string;            // HMAC for short-lived media URLs
  uploadMaxImage: number;
  uploadMaxVideo: number;
  uploadMaxFile: number;
  catalogPath: string;
}

export interface Deps {
  db: Db;
  clock: Clock;
  storage: Storage;
  mail: MailAdapter;
  ai: AiProviderFactory;
  cfg: ServerConfig;
}

export interface AuthUser { id: string; publicId: string; fullName: string; email: string; deviceId: string; tokenHash: string; status: string }
export interface AuthAdmin { id: string; username: string; displayName: string; role: string; permissions: string[]; tokenHash: string }

export interface Ctx {
  req: Request;
  url: URL;
  params: Record<string, string>;
  ip: string;
  deps: Deps;
  user?: AuthUser;
  admin?: AuthAdmin;
  lang: 'ar' | 'en';
}

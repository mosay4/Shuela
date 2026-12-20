// Portable database interface. The Node implementation uses the built-in node:sqlite;
// a Cloudflare D1 adapter implements the same four async methods (see d1.ts).
// Rule for service code: atomic changes are single conditional statements or db.batch().
import { DatabaseSync } from 'node:sqlite';
import { readdirSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

export type Param = string | number | null | bigint | Uint8Array;
export type Row = Record<string, any>;
export interface Stmt { sql: string; params?: Param[] }
export interface RunResult { changes: number }

export interface Db {
  all<T = Row>(sql: string, params?: Param[]): Promise<T[]>;
  get<T = Row>(sql: string, params?: Param[]): Promise<T | undefined>;
  run(sql: string, params?: Param[]): Promise<RunResult>;
  /** Executes all statements in one transaction; all or nothing. */
  batch(stmts: Stmt[]): Promise<RunResult[]>;
  close?(): void;
}

function clean(params: Param[] = []): any[] {
  return params.map((p) => (p === undefined ? null : typeof p === 'boolean' ? (p ? 1 : 0) : p));
}

export class NodeSqliteDb implements Db {
  readonly raw: DatabaseSync;
  private cache = new Map<string, any>();

  constructor(path: string) {
    this.raw = new DatabaseSync(path);
    this.raw.exec('PRAGMA journal_mode = WAL');
    this.raw.exec('PRAGMA synchronous = NORMAL');
    this.raw.exec('PRAGMA foreign_keys = ON');
    this.raw.exec('PRAGMA busy_timeout = 5000');
    this.raw.exec('PRAGMA temp_store = MEMORY');
    this.raw.exec('PRAGMA cache_size = -16000');
  }

  private prep(sql: string) {
    let s = this.cache.get(sql);
    if (!s) {
      s = this.raw.prepare(sql);
      if (this.cache.size > 500) this.cache.clear();
      this.cache.set(sql, s);
    }
    return s;
  }

  async all<T = Row>(sql: string, params?: Param[]): Promise<T[]> {
    return this.prep(sql).all(...clean(params)) as T[];
  }
  async get<T = Row>(sql: string, params?: Param[]): Promise<T | undefined> {
    return (this.prep(sql).get(...clean(params)) as T) ?? undefined;
  }
  async run(sql: string, params?: Param[]): Promise<RunResult> {
    const r = this.prep(sql).run(...clean(params));
    return { changes: Number(r.changes) };
  }
  async batch(stmts: Stmt[]): Promise<RunResult[]> {
    this.raw.exec('BEGIN IMMEDIATE');
    try {
      const out = stmts.map((s) => ({ changes: Number(this.prep(s.sql).run(...clean(s.params)).changes) }));
      this.raw.exec('COMMIT');
      return out;
    } catch (e) {
      this.raw.exec('ROLLBACK');
      throw e;
    }
  }
  close() { this.raw.close(); }

  /** Online, consistent copy of the live database (backup). */
  backupTo(path: string) {
    this.raw.prepare('VACUUM INTO ?').run(path);
  }
}

const MIGRATIONS_DIR = join(dirname(fileURLToPath(import.meta.url)), 'migrations');

export async function migrate(db: NodeSqliteDb) {
  db.raw.exec('CREATE TABLE IF NOT EXISTS schema_migrations (name TEXT PRIMARY KEY, applied_at INTEGER NOT NULL)');
  const done = new Set((await db.all<{ name: string }>('SELECT name FROM schema_migrations')).map((r) => r.name));
  const files = readdirSync(MIGRATIONS_DIR).filter((f) => f.endsWith('.sql')).sort();
  for (const f of files) {
    if (done.has(f)) continue;
    const sql = readFileSync(join(MIGRATIONS_DIR, f), 'utf8');
    db.raw.exec('BEGIN');
    try {
      db.raw.exec(sql);
      db.raw.prepare('INSERT INTO schema_migrations(name, applied_at) VALUES (?, ?)').run(f, Date.now());
      db.raw.exec('COMMIT');
    } catch (e) {
      db.raw.exec('ROLLBACK');
      throw new Error(`migration ${f} failed: ${(e as Error).message}`);
    }
  }
}

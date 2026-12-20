// Cloudflare D1 adapter — same interface as NodeSqliteDb so services run unchanged on Workers.
// Not deployed yet (needs the owner's Cloudflare account); kept compiling as part of the typecheck.
import type { Db, Param, Row, RunResult, Stmt } from './db.ts';

interface D1Prepared { bind(...v: unknown[]): D1Prepared; all(): Promise<{ results: unknown[] }>; first(): Promise<unknown>; run(): Promise<{ meta: { changes: number } }> }
interface D1Like { prepare(sql: string): D1Prepared; batch(s: D1Prepared[]): Promise<{ meta: { changes: number } }[]> }

export class D1Db implements Db {
  private d1: D1Like;
  constructor(d1: D1Like) { this.d1 = d1; }
  async all<T = Row>(sql: string, params: Param[] = []) { return (await this.d1.prepare(sql).bind(...params).all()).results as T[]; }
  async get<T = Row>(sql: string, params: Param[] = []) { return ((await this.d1.prepare(sql).bind(...params).first()) ?? undefined) as T | undefined; }
  async run(sql: string, params: Param[] = []): Promise<RunResult> { return { changes: (await this.d1.prepare(sql).bind(...params).run()).meta.changes }; }
  async batch(stmts: Stmt[]): Promise<RunResult[]> {
    const res = await this.d1.batch(stmts.map((s) => this.d1.prepare(s.sql).bind(...(s.params ?? []))));
    return res.map((r) => ({ changes: r.meta.changes }));
  }
}

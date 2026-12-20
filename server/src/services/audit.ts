import type { Ctx } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { newId } from '../lib/crypto.ts';

export function auditStmt(c: Ctx, action: string, entity: string | null, entityId: string | null, data?: unknown): Stmt {
  const actorType = c.admin ? 'admin' : c.user ? 'user' : 'system';
  const actorId = c.admin?.id ?? c.user?.id ?? null;
  return {
    sql: 'INSERT INTO audit_log(id,actor_type,actor_id,action,entity,entity_id,data,created_at) VALUES (?,?,?,?,?,?,?,?)',
    params: [newId(), actorType, actorId, action, entity, entityId, data === undefined ? null : JSON.stringify(data), c.deps.clock.now()],
  };
}

export async function audit(c: Ctx, action: string, entity: string | null, entityId: string | null, data?: unknown) {
  const s = auditStmt(c, action, entity, entityId, data);
  await c.deps.db.run(s.sql, s.params);
}

export const parse = <T = any>(s: string | null | undefined, def: T): T => {
  if (s === null || s === undefined || s === '') return def;
  try { return JSON.parse(s) as T; } catch { return def; }
};

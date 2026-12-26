// Separate service (shuela-video): reads uploaded videos one at a time, never slowing the API.
import { join, resolve } from 'node:path';
import { NodeSqliteDb } from './db/db.ts';
import { systemClock, type Deps } from './context.ts';
import { dropOldCopies, lightenNext, readNext } from './services/video_reader.ts';

const DATA = resolve(process.env.SHUELA_DATA ?? '/var/lib/shuela');
const ROOT = join(DATA, 'storage');
const db = new NodeSqliteDb(join(DATA, 'shuela.db'));
const deps = { db, clock: systemClock } as unknown as Deps;
await db.run("UPDATE lessons SET analysis_status = 'queued', analysis_note = NULL WHERE analysis_status = 'running'"); // interrupted by a restart
for (const sig of ['SIGTERM', 'SIGINT'] as const) process.on(sig, () => { db.close(); process.exit(0); });
for (;;) {
  let more = false;
  try { more = await lightenNext(deps, ROOT) || await readNext(deps, ROOT); if (!more) await dropOldCopies(deps, ROOT); } catch (e) { console.error('[shuela-video]', e); }
  if (!more) await new Promise((r) => setTimeout(r, 10_000));
}

// Reads printed text out of an image a student sends to Farouq, so a text-only model can still help
// with a screenshot. Uses the machine's `tesseract` when present; returns '' in every other case.
import { spawn } from 'node:child_process';

let queue: Promise<unknown> = Promise.resolve();

function run(bytes: Uint8Array, timeoutMs: number): Promise<string> {
  return new Promise((done) => {
    let out = '', over = false;
    const end = (s: string) => { if (!over) { over = true; clearTimeout(t); done(s); } };
    const p = spawn('tesseract', ['stdin', 'stdout', '-l', 'ara+eng'], { env: { ...process.env, OMP_THREAD_LIMIT: '1' }, stdio: ['pipe', 'pipe', 'ignore'] });
    const t = setTimeout(() => { p.kill('SIGKILL'); end(''); }, timeoutMs);
    p.on('error', () => end(''));
    p.stdin.on('error', () => {});
    p.stdout.on('data', (d) => { if (out.length < 20_000) out += d; });
    p.on('close', (code) => end(code === 0 ? out.replace(/[ \t]+/g, ' ').replace(/\n\s*\n+/g, '\n').trim().slice(0, 3000) : ''));
    p.stdin.end(bytes);
  });
}

/** One image at a time, so a burst of pictures never loads the server. */
export function readImageText(bytes: Uint8Array): Promise<string> {
  const job = queue.then(() => run(bytes, 20_000));
  queue = job.catch(() => {});
  return job;
}

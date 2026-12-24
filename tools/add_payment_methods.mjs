// Adds the payment methods of the 24-12 round (logos only; the transfer details are typed by the administration).
// Usage: node add_payment_methods.mjs /path/shuela.db — safe to run again: existing methods are left as they are.
import { DatabaseSync } from 'node:sqlite';
import { randomUUID } from 'node:crypto';
const db = new DatabaseSync(process.argv[2]);
db.exec('PRAGMA busy_timeout = 5000');
const NEW = [
  ['محفظة جيب', 'Jeep wallet', 'bank', ['jeep']],
  ['بنك الكريمي', 'Al-Kuraimi Bank', 'bank', ['kuraimi']],
  ['بنك القطيبي', 'Al-Qutaibi Bank', 'bank', ['qutaibi']],
  ['الحوالة عبر شبكة محلية', 'Local transfer networks', 'network', ['najm', 'emtiaz', 'hazmi', 'dadia', 'akwa', 'saree']],
  ['ويسترن يونيون وموني جرام', 'Western Union & MoneyGram', 'international', ['westernunion', 'moneygram']],
];
const rows = db.prepare('SELECT id, name_ar, logos FROM payment_methods WHERE deleted_at IS NULL').all();
let sort = 0;
for (const [ar, en, kind, logos] of NEW) {
  sort++;
  const had = rows.find((r) => JSON.parse(r.logos || '[]').includes(logos[0]));
  if (had) { db.prepare('UPDATE payment_methods SET sort = ? WHERE id = ?').run(sort, had.id); console.log('kept', had.name_ar); continue; }
  db.prepare("INSERT INTO payment_methods(id,name_ar,name_en,beneficiary,account,currencies,instructions_ar,instructions_en,active,kind,logos,sort,created_at) VALUES (?,?,?,'','',?,'','',1,?,?,?,?)")
    .run(randomUUID(), ar, en, JSON.stringify(['YER', 'SAR', 'USD']), kind, JSON.stringify(logos), sort, Date.now());
  console.log('added', ar);
}

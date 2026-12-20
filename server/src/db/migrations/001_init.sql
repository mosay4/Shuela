-- SHUELA Education — initial schema (SQLite / Cloudflare D1 compatible).
-- Conventions: TEXT ids (random), INTEGER epoch-milliseconds timestamps, money in minor units (INTEGER),
-- JSON columns stored as TEXT. Soft delete via deleted_at where history must be protected.

-- ───────────── Identity ─────────────
CREATE TABLE admins (
  id TEXT PRIMARY KEY,
  username TEXT NOT NULL UNIQUE COLLATE NOCASE,
  display_name TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'admin',            -- owner | admin | (future: staff)
  permissions TEXT NOT NULL DEFAULT '["*"]',     -- JSON list, '*' = full
  disabled INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  password_changed_at INTEGER
);

CREATE TABLE admin_sessions (
  token_hash TEXT PRIMARY KEY,
  admin_id TEXT NOT NULL REFERENCES admins(id),
  user_agent TEXT,
  created_at INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL,
  revoked_at INTEGER
);
CREATE INDEX idx_admin_sessions_admin ON admin_sessions(admin_id, revoked_at);

CREATE TABLE users (
  id TEXT PRIMARY KEY,
  public_id TEXT NOT NULL UNIQUE,                -- short id shown to admins & watermark
  full_name TEXT NOT NULL,                       -- four-part certificate name
  email TEXT NOT NULL UNIQUE COLLATE NOCASE,
  email_verified INTEGER NOT NULL DEFAULT 0,
  whatsapp TEXT,
  country_code TEXT,
  password_hash TEXT,                            -- NULL for Google-only accounts
  google_sub TEXT UNIQUE,
  avatar_file TEXT,
  name_confirmed_at INTEGER,                     -- confirmed before first certificate
  name_locked INTEGER NOT NULL DEFAULT 0,        -- after first certificate → admin request only
  bound_device_id TEXT,
  status TEXT NOT NULL DEFAULT 'active',         -- active | banned
  ban_reason TEXT,
  ban_until INTEGER,                             -- NULL = permanent when banned
  lang TEXT NOT NULL DEFAULT 'ar',
  admin_notes TEXT,
  created_at INTEGER NOT NULL,
  last_seen_at INTEGER
);
CREATE INDEX idx_users_created ON users(created_at);
CREATE INDEX idx_users_seen ON users(last_seen_at);

CREATE TABLE devices (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  fingerprint TEXT NOT NULL,                     -- hash(androidId + install id)
  model TEXT,
  platform TEXT,
  bound_at INTEGER NOT NULL,
  unbound_at INTEGER,
  UNIQUE(user_id, fingerprint)
);

CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  device_id TEXT NOT NULL REFERENCES devices(id),
  created_at INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL,
  revoked_at INTEGER,
  revoke_reason TEXT
);
CREATE INDEX idx_sessions_user ON sessions(user_id, revoked_at);

CREATE TABLE email_codes (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL COLLATE NOCASE,
  purpose TEXT NOT NULL,                         -- verify | reset | device
  code_hash TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  consumed_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_email_codes_lookup ON email_codes(email, purpose, created_at);

CREATE TABLE mail_outbox (                       -- console mail adapter (until a provider is configured)
  id TEXT PRIMARY KEY,
  to_email TEXT NOT NULL,
  subject TEXT NOT NULL,
  body TEXT NOT NULL,
  provider TEXT NOT NULL,
  status TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE TABLE device_requests (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  old_device_id TEXT,
  new_fingerprint TEXT NOT NULL,
  new_model TEXT,
  new_platform TEXT,
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',        -- pending | approved | rejected
  decided_by TEXT,
  decided_at INTEGER,
  decision_note TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_device_requests_status ON device_requests(status, created_at);
CREATE UNIQUE INDEX uq_device_requests_pending ON device_requests(user_id) WHERE status = 'pending';

CREATE TABLE name_requests (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  old_name TEXT NOT NULL,
  new_name TEXT NOT NULL,
  reason TEXT,
  status TEXT NOT NULL DEFAULT 'pending',
  decided_by TEXT,
  decided_at INTEGER,
  decision_note TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_name_requests_status ON name_requests(status, created_at);

-- ───────────── Files ─────────────
CREATE TABLE files (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,                            -- cover | thumb | video | attachment | receipt | avatar | banner | farouq | cert_template | support | brand
  storage_key TEXT NOT NULL,
  mime TEXT NOT NULL,
  size INTEGER NOT NULL,
  sha256 TEXT NOT NULL,
  is_public INTEGER NOT NULL DEFAULT 0,
  owner_type TEXT,
  owner_id TEXT,
  width INTEGER,
  height INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_files_sha ON files(sha256);

-- ───────────── Catalog ─────────────
CREATE TABLE categories (
  id TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);

CREATE TABLE instructors (
  id TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  bio_ar TEXT,
  bio_en TEXT,
  photo_file TEXT,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);

CREATE TABLE courses (
  id TEXT PRIMARY KEY,
  category_id TEXT REFERENCES categories(id),
  instructor_id TEXT REFERENCES instructors(id),
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  summary_ar TEXT NOT NULL DEFAULT '',
  summary_en TEXT NOT NULL DEFAULT '',
  outcomes TEXT NOT NULL DEFAULT '[]',           -- JSON [{ar,en}]
  features TEXT NOT NULL DEFAULT '[]',           -- JSON [{ar,en}]
  level TEXT NOT NULL DEFAULT 'beginner',        -- beginner | intermediate | advanced
  cover_file TEXT,
  icon TEXT,
  status TEXT NOT NULL DEFAULT 'draft',          -- draft | published | hidden | archived
  publish_at INTEGER,                            -- scheduled publication
  sort INTEGER NOT NULL DEFAULT 0,
  beneficiaries_adjust INTEGER NOT NULL DEFAULT 0, -- documented admin correction / imported previous students
  duration_days INTEGER,                         -- NULL → rules.subscription.defaultDays
  deleted_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_courses_listing ON courses(status, deleted_at, sort);

CREATE TABLE course_prices (
  course_id TEXT NOT NULL REFERENCES courses(id),
  currency TEXT NOT NULL,                        -- YER | SAR | USD
  price_minor INTEGER NOT NULL,                  -- final purchase price
  compare_minor INTEGER,                         -- original price shown struck-through
  renew_minor INTEGER NOT NULL,
  PRIMARY KEY (course_id, currency)
);

CREATE TABLE beneficiary_adjustments (
  id TEXT PRIMARY KEY,
  course_id TEXT NOT NULL REFERENCES courses(id),
  delta INTEGER NOT NULL,
  reason TEXT NOT NULL,
  import_ref TEXT,                               -- de-duplicates imports of previous students
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  UNIQUE(course_id, import_ref)
);

CREATE TABLE sections (
  id TEXT PRIMARY KEY,
  course_id TEXT NOT NULL REFERENCES courses(id),
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_sections_course ON sections(course_id, deleted_at, sort);

CREATE TABLE lessons (
  id TEXT PRIMARY KEY,
  course_id TEXT NOT NULL REFERENCES courses(id),
  section_id TEXT NOT NULL REFERENCES sections(id),
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  description_ar TEXT NOT NULL DEFAULT '',
  description_en TEXT NOT NULL DEFAULT '',
  duration_sec INTEGER NOT NULL DEFAULT 0,
  thumb_file TEXT,
  video_kind TEXT NOT NULL DEFAULT 'none',       -- none | file | url
  video_ref TEXT,                                -- file id or external URL
  video_version INTEGER NOT NULL DEFAULT 1,
  transcript TEXT NOT NULL DEFAULT '',           -- "[mm:ss] text" lines, indexed for Farouq
  is_required INTEGER NOT NULL DEFAULT 1,        -- counts toward the exam gate
  sort INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_lessons_section ON lessons(section_id, deleted_at, sort);
CREATE INDEX idx_lessons_course ON lessons(course_id, deleted_at);

CREATE TABLE attachments (
  id TEXT PRIMARY KEY,
  lesson_id TEXT NOT NULL REFERENCES lessons(id),
  title TEXT NOT NULL,
  file_id TEXT NOT NULL REFERENCES files(id),
  allow_download INTEGER NOT NULL DEFAULT 0,
  sort INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_attachments_lesson ON attachments(lesson_id, deleted_at);

CREATE TABLE reviews (
  id TEXT PRIMARY KEY,
  course_id TEXT NOT NULL REFERENCES courses(id),
  user_id TEXT NOT NULL REFERENCES users(id),
  stars INTEGER NOT NULL CHECK (stars BETWEEN 1 AND 5),
  body TEXT NOT NULL DEFAULT '',
  reply TEXT,
  replied_by TEXT,
  status TEXT NOT NULL DEFAULT 'visible',        -- visible | hidden
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  UNIQUE(course_id, user_id)
);
CREATE INDEX idx_reviews_course ON reviews(course_id, status, created_at);

-- ───────────── Payments & entitlement ─────────────
CREATE TABLE payment_methods (
  id TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  beneficiary TEXT NOT NULL DEFAULT '',
  account TEXT NOT NULL DEFAULT '',
  currencies TEXT NOT NULL DEFAULT '[]',
  instructions_ar TEXT NOT NULL DEFAULT '',
  instructions_en TEXT NOT NULL DEFAULT '',
  sort INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);

CREATE TABLE coupons (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE COLLATE NOCASE,
  kind TEXT NOT NULL,                            -- percent | fixed
  value INTEGER NOT NULL,                        -- percent (0-100) or minor units
  currency TEXT,                                 -- required for fixed
  course_id TEXT,
  user_id TEXT,
  starts_at INTEGER,
  ends_at INTEGER,
  max_uses INTEGER,
  max_per_user INTEGER NOT NULL DEFAULT 1,
  stackable INTEGER NOT NULL DEFAULT 0,          -- combine with course discount
  active INTEGER NOT NULL DEFAULT 1,
  created_by TEXT,
  created_at INTEGER NOT NULL
);

CREATE TABLE orders (
  id TEXT PRIMARY KEY,
  number INTEGER NOT NULL UNIQUE,
  user_id TEXT NOT NULL REFERENCES users(id),
  course_id TEXT NOT NULL REFERENCES courses(id),
  kind TEXT NOT NULL,                            -- purchase | renewal
  currency TEXT NOT NULL,
  base_minor INTEGER NOT NULL,
  discount_minor INTEGER NOT NULL DEFAULT 0,
  final_minor INTEGER NOT NULL,
  coupon_id TEXT,
  method_id TEXT,
  status TEXT NOT NULL,                          -- awaiting_receipt | pending_review | reupload_requested | approved | rejected | cancelled
  receipt_file TEXT,
  receipt_sha256 TEXT,
  snapshot TEXT NOT NULL,                        -- frozen order details (JSON)
  policy TEXT NOT NULL,                          -- entitlement policy frozen at purchase (JSON)
  decided_by TEXT,
  decided_at INTEGER,
  decision_reason TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_orders_status ON orders(status, created_at);
CREATE INDEX idx_orders_user ON orders(user_id, course_id, status);
CREATE INDEX idx_orders_receipt ON orders(receipt_sha256);

CREATE TABLE coupon_redemptions (
  id TEXT PRIMARY KEY,
  coupon_id TEXT NOT NULL REFERENCES coupons(id),
  order_id TEXT NOT NULL UNIQUE REFERENCES orders(id),
  user_id TEXT NOT NULL,
  discount_minor INTEGER NOT NULL,
  currency TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'reserved',       -- reserved | used | released
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_coupon_redemptions ON coupon_redemptions(coupon_id, user_id, status);

CREATE TABLE subscriptions (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  course_id TEXT NOT NULL REFERENCES courses(id),
  starts_at INTEGER NOT NULL,
  ends_at INTEGER NOT NULL,
  cycle INTEGER NOT NULL DEFAULT 1,              -- increments on renewal after expiry/exhaustion → new exam attempts
  suspended_at INTEGER,
  suspend_reason TEXT,
  policy TEXT NOT NULL,                          -- frozen entitlement policy (JSON)
  reminded TEXT NOT NULL DEFAULT '[]',           -- reminder keys already sent for this period
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  UNIQUE(user_id, course_id)
);
CREATE INDEX idx_subscriptions_end ON subscriptions(ends_at);
CREATE INDEX idx_subscriptions_course ON subscriptions(course_id, ends_at);

CREATE TABLE entitlement_events (                -- every activation / extension; one per source
  id TEXT PRIMARY KEY,
  subscription_id TEXT NOT NULL REFERENCES subscriptions(id),
  source TEXT NOT NULL,                          -- order | grant | free_coupon | admin_extend
  source_id TEXT NOT NULL,
  days INTEGER NOT NULL,
  starts_at INTEGER NOT NULL,
  ends_at INTEGER NOT NULL,
  actor TEXT,
  created_at INTEGER NOT NULL,
  UNIQUE(source, source_id)
);

CREATE TABLE grants (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  course_id TEXT NOT NULL REFERENCES courses(id),
  reason_kind TEXT NOT NULL,                     -- gift | contest | compensation | scholarship | cash
  days INTEGER NOT NULL,
  cash_minor INTEGER,
  cash_currency TEXT,
  note TEXT,
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE TABLE ledger (                            -- auditable money movements, one row per real event
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,                            -- payment | cash | expense
  source TEXT NOT NULL,                          -- order | grant | expense
  source_id TEXT NOT NULL,
  user_id TEXT,
  course_id TEXT,
  currency TEXT NOT NULL,
  amount_minor INTEGER NOT NULL,
  method_id TEXT,
  category TEXT,                                 -- expenses: hosting | farouq | marketing | other
  note TEXT,
  occurred_at INTEGER NOT NULL,
  created_by TEXT,
  created_at INTEGER NOT NULL,
  UNIQUE(source, source_id)
);
CREATE INDEX idx_ledger_time ON ledger(kind, occurred_at);
CREATE INDEX idx_ledger_course ON ledger(course_id, occurred_at);

-- ───────────── Learning progress ─────────────
CREATE TABLE progress (
  user_id TEXT NOT NULL,
  lesson_id TEXT NOT NULL,
  video_version INTEGER NOT NULL DEFAULT 1,
  ranges TEXT NOT NULL DEFAULT '[]',             -- merged [[start,end],...] seconds actually watched
  watched_sec INTEGER NOT NULL DEFAULT 0,
  duration_sec INTEGER NOT NULL DEFAULT 0,
  last_position INTEGER NOT NULL DEFAULT 0,
  completed_at INTEGER,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, lesson_id)
);

CREATE TABLE last_watch (
  user_id TEXT NOT NULL,
  course_id TEXT NOT NULL,
  lesson_id TEXT NOT NULL,
  position INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, course_id)
);

CREATE TABLE saved_lessons (
  user_id TEXT NOT NULL,
  lesson_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, lesson_id)
);

-- ───────────── Exam & certificates ─────────────
CREATE TABLE exam_questions (
  id TEXT PRIMARY KEY,
  course_id TEXT NOT NULL REFERENCES courses(id),
  kind TEXT NOT NULL,                            -- tf | mcq
  text_ar TEXT NOT NULL,
  text_en TEXT NOT NULL DEFAULT '',
  choices TEXT NOT NULL,                         -- JSON [{id,ar,en}]
  correct_choice TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_exam_questions_course ON exam_questions(course_id, deleted_at, sort);

CREATE TABLE exam_versions (                     -- immutable published bank + key, kept apart from display data
  id TEXT PRIMARY KEY,
  course_id TEXT NOT NULL REFERENCES courses(id),
  version INTEGER NOT NULL,
  questions TEXT NOT NULL,                       -- JSON incl. keys (never sent to clients)
  created_by TEXT,
  created_at INTEGER NOT NULL,
  UNIQUE(course_id, version)
);

CREATE TABLE exam_attempts (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  course_id TEXT NOT NULL REFERENCES courses(id),
  cycle INTEGER NOT NULL,
  attempt_no INTEGER NOT NULL,
  exam_version_id TEXT NOT NULL REFERENCES exam_versions(id),
  policy TEXT NOT NULL,                          -- frozen exam policy (pass %, delay, attempts)
  layout TEXT NOT NULL,                          -- frozen random order of questions + choices
  answers TEXT NOT NULL DEFAULT '{}',
  status TEXT NOT NULL DEFAULT 'in_progress',    -- in_progress | submitted
  submitted_at INTEGER,
  correct_count INTEGER,
  score_pct REAL,
  passed INTEGER,
  result_available_at INTEGER,
  published_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  UNIQUE(user_id, course_id, cycle, attempt_no)
);
CREATE INDEX idx_attempts_user ON exam_attempts(user_id, status);
CREATE INDEX idx_attempts_publish ON exam_attempts(published_at, result_available_at);

CREATE TABLE certificates (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,                     -- random, non-sequential, used in QR
  serial TEXT NOT NULL UNIQUE,                   -- human certificate number
  user_id TEXT NOT NULL REFERENCES users(id),
  course_id TEXT NOT NULL REFERENCES courses(id),
  attempt_id TEXT UNIQUE,                        -- one certificate per passing attempt
  holder_name TEXT NOT NULL,
  course_title_ar TEXT NOT NULL,
  course_title_en TEXT NOT NULL,
  score_pct REAL NOT NULL,
  original_score_pct REAL NOT NULL,
  status TEXT NOT NULL DEFAULT 'valid',          -- valid | revoked
  revoke_reason TEXT,
  reissued_from TEXT,
  issued_at INTEGER NOT NULL,
  created_by TEXT,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_certificates_user ON certificates(user_id);

CREATE TABLE cert_templates (
  scope TEXT PRIMARY KEY,                        -- 'default' or course id
  image_file TEXT,
  layout TEXT NOT NULL,                          -- JSON fields {name, course, score, code, date, qr}
  updated_by TEXT,
  updated_at INTEGER NOT NULL
);

-- ───────────── Jobs (durable, idempotent) ─────────────
CREATE TABLE jobs (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  dedupe_key TEXT NOT NULL UNIQUE,
  run_at INTEGER NOT NULL,
  payload TEXT NOT NULL DEFAULT '{}',
  status TEXT NOT NULL DEFAULT 'pending',        -- pending | running | done | failed
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  locked_until INTEGER,
  created_at INTEGER NOT NULL,
  done_at INTEGER
);
CREATE INDEX idx_jobs_due ON jobs(status, run_at);

-- ───────────── Notifications & support ─────────────
CREATE TABLE notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  link TEXT,
  image_file TEXT,
  broadcast_id TEXT,
  dedupe_key TEXT UNIQUE,
  created_at INTEGER NOT NULL,
  read_at INTEGER
);
CREATE INDEX idx_notifications_user ON notifications(user_id, created_at);

CREATE TABLE admin_notifications (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  link TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_admin_notifications ON admin_notifications(created_at);

CREATE TABLE broadcasts (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  link TEXT,
  image_file TEXT,
  audience TEXT NOT NULL,                        -- JSON {type: all|course|users|status, ...}
  scheduled_at INTEGER,
  status TEXT NOT NULL,                          -- scheduled | sent | cancelled
  sent_count INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  sent_at INTEGER
);

CREATE TABLE support_threads (
  id TEXT PRIMARY KEY,
  user_id TEXT,                                  -- NULL for guests / device-blocked
  guest_name TEXT,
  guest_contact TEXT,
  guest_token_hash TEXT,
  order_id TEXT,
  status TEXT NOT NULL DEFAULT 'open',           -- open | closed
  unread_admin INTEGER NOT NULL DEFAULT 0,
  unread_user INTEGER NOT NULL DEFAULT 0,
  last_message_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_support_threads ON support_threads(status, last_message_at);
CREATE INDEX idx_support_user ON support_threads(user_id);

CREATE TABLE support_messages (
  id TEXT PRIMARY KEY,
  thread_id TEXT NOT NULL REFERENCES support_threads(id),
  sender TEXT NOT NULL,                          -- user | admin
  admin_id TEXT,
  body TEXT NOT NULL DEFAULT '',
  image_file TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_support_messages ON support_messages(thread_id, created_at);

-- ───────────── Farouq (AI advisor) ─────────────
CREATE TABLE farouq_messages (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  course_id TEXT NOT NULL,
  role TEXT NOT NULL,                            -- user | assistant
  content TEXT NOT NULL,
  context TEXT,                                  -- JSON {lessonId, second}
  attachment_file TEXT,
  pinned INTEGER NOT NULL DEFAULT 0,
  tokens_in INTEGER NOT NULL DEFAULT 0,
  tokens_out INTEGER NOT NULL DEFAULT 0,
  cost_micros INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_farouq_messages ON farouq_messages(user_id, course_id, created_at);

CREATE TABLE farouq_memory (
  user_id TEXT NOT NULL,
  course_id TEXT NOT NULL,
  summary TEXT NOT NULL DEFAULT '',
  wiped_at INTEGER,                              -- derived memory may only be rebuilt from messages newer than this
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, course_id)
);

CREATE VIRTUAL TABLE knowledge_fts USING fts5(
  course_id UNINDEXED, lesson_id UNINDEXED, second UNINDEXED, text,
  tokenize = 'unicode61 remove_diacritics 2'
);

-- ───────────── Banners, remote config, audit ─────────────
CREATE TABLE banners (
  id TEXT PRIMARY KEY,
  image_file TEXT NOT NULL,
  title TEXT,
  target TEXT,                                   -- internal destination e.g. course:<id>
  sort INTEGER NOT NULL DEFAULT 0,
  duration_ms INTEGER NOT NULL DEFAULT 5000,
  aspect REAL NOT NULL DEFAULT 3.2,
  active INTEGER NOT NULL DEFAULT 1,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
);

CREATE TABLE config_versions (
  version INTEGER PRIMARY KEY,
  data TEXT NOT NULL,                            -- full validated document
  note TEXT,
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  publish_at INTEGER,                            -- scheduled
  published_at INTEGER,
  status TEXT NOT NULL                           -- published | scheduled | cancelled | superseded
);

CREATE TABLE config_draft (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  data TEXT NOT NULL,
  base_version INTEGER NOT NULL,
  revision INTEGER NOT NULL,                     -- optimistic concurrency between admins
  updated_by TEXT,
  updated_at INTEGER NOT NULL
);

CREATE TABLE settings (                          -- server-only integration settings & secrets
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_by TEXT,
  updated_at INTEGER NOT NULL
);

CREATE TABLE audit_log (
  id TEXT PRIMARY KEY,
  actor_type TEXT NOT NULL,                      -- admin | user | system
  actor_id TEXT,
  action TEXT NOT NULL,
  entity TEXT,
  entity_id TEXT,
  data TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_audit_time ON audit_log(created_at);
CREATE INDEX idx_audit_entity ON audit_log(entity, entity_id);

CREATE TABLE counters (
  name TEXT PRIMARY KEY,
  value INTEGER NOT NULL
);

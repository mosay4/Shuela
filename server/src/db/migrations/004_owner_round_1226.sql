-- Owner round 26-12: tools store (encrypted, licensed to one phone), repeating messages, lighter videos.
CREATE TABLE tools (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,                     -- short latin name used inside the delivered file
  kind TEXT NOT NULL DEFAULT 'skill',            -- skill (encrypted file) | service (e.g. a subscription, delivered as text)
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL DEFAULT '',
  card_ar TEXT NOT NULL DEFAULT '',
  card_en TEXT NOT NULL DEFAULT '',
  summary_ar TEXT NOT NULL DEFAULT '',
  summary_en TEXT NOT NULL DEFAULT '',
  features TEXT NOT NULL DEFAULT '[]',
  cover_file TEXT,
  gallery TEXT NOT NULL DEFAULT '[]',            -- public picture ids: samples of the result
  demo_file TEXT,                                -- public video id
  display_currency TEXT,
  seats INTEGER NOT NULL DEFAULT 1,              -- people covered by one purchase
  strict INTEGER NOT NULL DEFAULT 0,             -- 1 = opens only after this server confirms
  version INTEGER NOT NULL DEFAULT 0,            -- rises with every change of its files
  status TEXT NOT NULL DEFAULT 'draft',          -- draft | published | hidden
  sort INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE tool_prices (
  tool_id TEXT NOT NULL REFERENCES tools(id),
  currency TEXT NOT NULL,
  price_minor INTEGER NOT NULL,
  compare_minor INTEGER,
  PRIMARY KEY (tool_id, currency)
);
CREATE TABLE tool_files (                        -- the originals, encrypted on disk
  id TEXT PRIMARY KEY,
  tool_id TEXT NOT NULL REFERENCES tools(id),
  name TEXT NOT NULL,
  storage_key TEXT NOT NULL,
  size INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  deleted_at INTEGER
);
CREATE INDEX idx_tool_files ON tool_files(tool_id, deleted_at);
CREATE TABLE lesson_tools (
  lesson_id TEXT NOT NULL,
  tool_id TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (lesson_id, tool_id)
);
CREATE TABLE tool_orders (                       -- ids start with "tool_"; numbers share the course counter
  id TEXT PRIMARY KEY,
  number INTEGER NOT NULL UNIQUE,
  user_id TEXT NOT NULL REFERENCES users(id),
  tool_id TEXT NOT NULL REFERENCES tools(id),
  currency TEXT NOT NULL,
  final_minor INTEGER NOT NULL,
  method_id TEXT,
  status TEXT NOT NULL,
  receipt_file TEXT,
  receipt_sha256 TEXT,
  snapshot TEXT NOT NULL,
  device_id TEXT NOT NULL,                       -- the phone it was bought on
  delivery TEXT,                                 -- service: what the student receives
  decided_by TEXT,
  decided_at INTEGER,
  decision_reason TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_tool_orders_status ON tool_orders(status, created_at);
CREATE INDEX idx_tool_orders_user ON tool_orders(user_id, tool_id, status);
CREATE TABLE tool_licenses (
  id TEXT PRIMARY KEY,
  serial TEXT NOT NULL UNIQUE,                   -- SHU-XXXX-XXXX, shown to people
  tool_id TEXT NOT NULL REFERENCES tools(id),
  order_id TEXT NOT NULL,
  user_id TEXT NOT NULL REFERENCES users(id),
  parent_id TEXT,                                -- a seat given by the buyer
  key_enc TEXT NOT NULL,                         -- this copy's key, encrypted with the server key
  device_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',         -- active | locked | revoked
  lock_reason TEXT,
  strikes INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  UNIQUE(order_id, user_id)
);
CREATE INDEX idx_tool_licenses_user ON tool_licenses(user_id, tool_id);
CREATE TABLE tool_codes (                        -- a usage code belongs to the first place that opens it
  code_hash TEXT PRIMARY KEY,
  license_id TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  env TEXT,
  refused INTEGER NOT NULL DEFAULT 0,
  opened_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_tool_codes ON tool_codes(license_id, created_at);
CREATE TABLE tool_requests (
  id TEXT PRIMARY KEY,
  license_id TEXT NOT NULL REFERENCES tool_licenses(id),
  user_id TEXT NOT NULL,
  kind TEXT NOT NULL,                            -- transfer | unlock
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',        -- pending | approved | rejected
  decision_note TEXT,
  decided_by TEXT,
  decided_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_tool_requests ON tool_requests(status, created_at);
CREATE UNIQUE INDEX idx_tool_requests_one ON tool_requests(license_id) WHERE status = 'pending';

ALTER TABLE ledger ADD COLUMN tool_id TEXT;

CREATE TABLE auto_messages (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  link TEXT,
  image_file TEXT,
  audience TEXT NOT NULL,
  every_days INTEGER NOT NULL,
  next_at INTEGER NOT NULL,
  active INTEGER NOT NULL DEFAULT 1,
  sent_times INTEGER NOT NULL DEFAULT 0,
  last_at INTEGER,
  last_count INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

-- The same resumable upload now also carries a tool's demo video and its files.
ALTER TABLE upload_sessions ADD COLUMN target TEXT NOT NULL DEFAULT 'lesson'; -- lesson | tool_demo | tool_file (lesson_id holds the target's id)
ALTER TABLE upload_sessions ADD COLUMN name TEXT;

ALTER TABLE lessons ADD COLUMN farouq_on INTEGER NOT NULL DEFAULT 1;   -- Farouq listens to this video and keeps what was said
ALTER TABLE lessons ADD COLUMN light_ref TEXT;                         -- smaller copy that starts at once on a slow connection
ALTER TABLE lessons ADD COLUMN light_status TEXT NOT NULL DEFAULT 'none'; -- none | queued | running | done | skip | failed
UPDATE lessons SET light_status = 'queued' WHERE video_kind = 'file' AND deleted_at IS NULL;

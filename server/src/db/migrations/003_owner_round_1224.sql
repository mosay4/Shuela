-- Owner round 24-12: phone push, payment logos, delayed certificates, resumable uploads, video analysis.
CREATE TABLE push_tokens (
  token TEXT PRIMARY KEY,
  owner TEXT NOT NULL,                           -- user | admin
  owner_id TEXT NOT NULL,
  session_hash TEXT NOT NULL,                    -- a signed-out or moved phone stops receiving by itself
  platform TEXT NOT NULL DEFAULT 'android',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_push_tokens_owner ON push_tokens(owner, owner_id);
CREATE TABLE push_outbox (
  id TEXT PRIMARY KEY,
  owner TEXT NOT NULL,
  owner_id TEXT,                                 -- NULL = every administrator
  note_id TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  link TEXT,
  image_file TEXT,
  attempts INTEGER NOT NULL DEFAULT 0,
  next_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_push_outbox_due ON push_outbox(next_at);

ALTER TABLE payment_methods ADD COLUMN kind TEXT NOT NULL DEFAULT 'bank';   -- bank | network | international
ALTER TABLE payment_methods ADD COLUMN logos TEXT NOT NULL DEFAULT '[]';    -- bundled logo names or uploaded file ids
UPDATE payment_methods SET logos = '["kuraimi"]' WHERE name_ar LIKE '%كريمي%';
UPDATE payment_methods SET logos = '["jeep"]' WHERE name_ar LIKE '%جيب%';

ALTER TABLE exam_attempts ADD COLUMN certificate_due_at INTEGER;

ALTER TABLE lessons ADD COLUMN auto_transcript TEXT NOT NULL DEFAULT '';    -- speech + on-screen text read from the video
ALTER TABLE lessons ADD COLUMN analysis_status TEXT NOT NULL DEFAULT 'none'; -- none | queued | running | done | failed
ALTER TABLE lessons ADD COLUMN analysis_note TEXT;
ALTER TABLE lessons ADD COLUMN analysis_at INTEGER;
UPDATE lessons SET analysis_status = 'queued' WHERE video_kind = 'file' AND deleted_at IS NULL;

CREATE TABLE upload_sessions (
  id TEXT PRIMARY KEY,
  admin_id TEXT NOT NULL,
  lesson_id TEXT NOT NULL,
  size INTEGER NOT NULL,
  chunk_size INTEGER NOT NULL,
  reset_progress INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE TABLE upload_chunks (
  session_id TEXT NOT NULL,
  idx INTEGER NOT NULL,
  PRIMARY KEY (session_id, idx)
);

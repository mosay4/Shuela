-- Owner round 21-12: course cards, lesson short texts, phone-to-phone transfer, Farouq attachments,
-- and "who released the result early" on exam attempts.
ALTER TABLE courses ADD COLUMN card_ar TEXT NOT NULL DEFAULT '';        -- one-line text under the card image
ALTER TABLE courses ADD COLUMN card_en TEXT NOT NULL DEFAULT '';
ALTER TABLE courses ADD COLUMN display_currency TEXT;                   -- USD | SAR | YER shown on the card (NULL = automatic)
ALTER TABLE lessons ADD COLUMN short_ar TEXT NOT NULL DEFAULT '';       -- short text in the list; description stays as the details
ALTER TABLE lessons ADD COLUMN short_en TEXT NOT NULL DEFAULT '';
-- 0 = decided by the old phone only; 1 = the student asked the administration (old phone lost).
ALTER TABLE device_requests ADD COLUMN escalated INTEGER NOT NULL DEFAULT 1;
CREATE INDEX idx_device_requests_user ON device_requests(user_id, new_fingerprint, created_at);
ALTER TABLE farouq_messages ADD COLUMN kind TEXT NOT NULL DEFAULT 'text'; -- text | image | voice
ALTER TABLE exam_attempts ADD COLUMN released_by TEXT;

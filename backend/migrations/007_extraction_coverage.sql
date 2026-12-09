BEGIN;

ALTER TABLE vela.session_receipt ADD COLUMN limited_indices integer[] NOT NULL DEFAULT '{}';

COMMIT;

BEGIN;
ALTER TABLE vela.session_receipt
    ADD COLUMN finished_at timestamptz,
    ADD COLUMN duration_seconds integer CHECK (duration_seconds BETWEEN 0 AND 86400),
    ADD CHECK ((finished_at IS NULL) = (duration_seconds IS NULL));
CREATE INDEX receipt_completed ON vela.session_receipt
    ((coalesce(finished_at, ended_at)) DESC, session_id DESC);
COMMIT;

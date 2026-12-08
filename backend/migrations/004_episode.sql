BEGIN;

-- Old receipts do not contain turn timestamps, and a receipt can have no facts.
ALTER TABLE vela.session_receipt
    ADD COLUMN started_at timestamptz,
    ADD COLUMN ended_at timestamptz,
    ADD COLUMN user_turns integer CHECK (user_turns >= 0),
    ADD CHECK (ended_at >= started_at);
CREATE INDEX receipt_ended_at ON vela.session_receipt (ended_at DESC, session_id);
CREATE INDEX fact_source_session ON vela.fact_event (source_session_id, effective_at DESC);

COMMIT;

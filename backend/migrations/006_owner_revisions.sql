BEGIN;

-- NULL source_session_id identifies a revision the owner made outside a conversation.
ALTER TABLE vela.fact_event ALTER COLUMN source_session_id DROP NOT NULL;
ALTER TABLE vela.fact_event ADD COLUMN revises uuid REFERENCES vela.fact_event(event_id) ON DELETE SET NULL;

-- Keep a cutoff for late-arriving calls without retaining the erased key text or value.
CREATE TABLE vela.forgotten_fact (
    key_digest bytea PRIMARY KEY,
    forgotten_at timestamptz NOT NULL
);

COMMIT;

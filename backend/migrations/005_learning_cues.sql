BEGIN;

-- A taught term can cue detection in a later session. It cannot answer a
-- question about what the learner has used and is never embedded as a fact.
CREATE TABLE vela.taught_term (
    term text PRIMARY KEY,
    first_taught_at timestamptz NOT NULL,
    source_session_id uuid NOT NULL
);

COMMIT;

BEGIN;

-- Only selected term identifiers, source session and observations are retained.
CREATE TABLE vela.vocab_practice (
    term text REFERENCES vela.vocab_target ON DELETE CASCADE,
    session_id uuid REFERENCES vela.session_receipt ON DELETE CASCADE,
    practiced_at timestamptz NOT NULL,
    assistant_mentioned boolean NOT NULL,
    asked_meaning boolean NOT NULL,
    repeated boolean NOT NULL,
    used_in_sentence boolean NOT NULL,
    PRIMARY KEY (term, session_id)
);
CREATE INDEX vocab_practice_recent ON vela.vocab_practice(term, practiced_at DESC);

CREATE VIEW vela.vocab_progress AS
    SELECT t.*, count(p.session_id) AS planned_sessions,
           count(*) FILTER (WHERE p.assistant_mentioned) AS assistant_sessions,
           count(*) FILTER (WHERE p.asked_meaning) AS asked_sessions,
           count(*) FILTER (WHERE p.repeated) AS repeated_sessions,
           count(*) FILTER (WHERE p.used_in_sentence) AS used_sessions,
           max(p.practiced_at) AS last_practiced_at
    FROM vela.vocab_target t LEFT JOIN vela.vocab_practice p USING (term)
    GROUP BY t.term;

COMMIT;

BEGIN;

ALTER TABLE vela.vocab_practice ADD COLUMN planned boolean NOT NULL DEFAULT true;

CREATE OR REPLACE VIEW vela.vocab_progress AS
    SELECT t.*, count(*) FILTER (WHERE p.planned) AS planned_sessions,
           count(*) FILTER (WHERE p.assistant_mentioned) AS assistant_sessions,
           count(*) FILTER (WHERE p.asked_meaning) AS asked_sessions,
           count(*) FILTER (WHERE p.repeated) AS repeated_sessions,
           count(*) FILTER (WHERE p.used_in_sentence) AS used_sessions,
           max(p.practiced_at) FILTER (WHERE p.planned) AS last_practiced_at,
           count(*) FILTER (WHERE p.assistant_contextual_use) AS assistant_context_sessions,
           count(*) FILTER (WHERE p.assistant_teaching) AS assistant_teaching_sessions,
           count(p.session_id) FILTER (WHERE p.assistant_contextual_use IS NULL) AS unclassified_sessions
    FROM vela.vocab_target t LEFT JOIN vela.vocab_practice p USING (term)
    GROUP BY t.term;

CREATE TABLE vela.vocab_example (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    term text NOT NULL,
    session_id uuid NOT NULL,
    spoken_at timestamptz NOT NULL,
    role text NOT NULL,
    kind text NOT NULL,
    sentence text NOT NULL CHECK (length(sentence) BETWEEN 1 AND 240),
    topic text,
    revision integer NOT NULL DEFAULT 1,
    FOREIGN KEY (term,session_id) REFERENCES vela.vocab_practice ON DELETE CASCADE,
    UNIQUE (term,session_id,kind),
    CHECK ((role='assistant' AND kind='assistant_use') OR
           (role='user' AND kind IN ('user_first','user_followup','user_after_cue')))
);
CREATE INDEX vocab_example_history ON vela.vocab_example(term,spoken_at DESC,id);

COMMIT;

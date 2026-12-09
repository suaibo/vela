BEGIN;

-- Earlier receipts contain no turns that could be reclassified.
ALTER TABLE vela.vocab_practice
    ADD COLUMN assistant_contextual_use boolean,
    ADD COLUMN assistant_teaching boolean;

CREATE OR REPLACE VIEW vela.vocab_progress AS
    SELECT t.*, count(p.session_id) AS planned_sessions,
           count(*) FILTER (WHERE p.assistant_mentioned) AS assistant_sessions,
           count(*) FILTER (WHERE p.asked_meaning) AS asked_sessions,
           count(*) FILTER (WHERE p.repeated) AS repeated_sessions,
           count(*) FILTER (WHERE p.used_in_sentence) AS used_sessions,
           max(p.practiced_at) AS last_practiced_at,
           count(*) FILTER (WHERE p.assistant_contextual_use) AS assistant_context_sessions,
           count(*) FILTER (WHERE p.assistant_teaching) AS assistant_teaching_sessions,
           count(p.session_id) FILTER (WHERE p.assistant_contextual_use IS NULL) AS unclassified_sessions
    FROM vela.vocab_target t LEFT JOIN vela.vocab_practice p USING (term)
    GROUP BY t.term;

COMMIT;

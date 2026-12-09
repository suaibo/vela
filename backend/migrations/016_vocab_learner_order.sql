BEGIN;

ALTER TABLE vela.vocab_example
    DROP CONSTRAINT vocab_example_check,
    ADD CONSTRAINT vocab_example_role_kind CHECK (
        (role='assistant' AND kind='assistant_use') OR
        (role='user' AND kind IN ('user_first','user_followup','user_after_cue','user_order_unknown'))
    );

-- Two different old examples can both have a documented tie. Keep both IDs.
ALTER TABLE vela.vocab_example DROP CONSTRAINT vocab_example_term_session_id_kind_key;
CREATE UNIQUE INDEX vocab_example_ordered_kind ON vela.vocab_example(term,session_id,kind)
    WHERE kind <> 'user_order_unknown';

CREATE TEMP TABLE vela_order_ties ON COMMIT DROP AS
    SELECT u.id,u.term,u.session_id,u.kind FROM vela.vocab_example u
    JOIN vela.vocab_example a USING (term,session_id,spoken_at)
    WHERE u.role='user' AND a.role='assistant';

UPDATE vela.vocab_example e SET kind='user_order_unknown', revision=e.revision+1
FROM vela_order_ties t WHERE t.id=e.id;

-- Withdraw only flags whose evidence was demoted and is no longer corroborated.
UPDATE vela.vocab_practice p SET repeated=false
WHERE (term,session_id) IN (SELECT term,session_id FROM vela_order_ties WHERE kind='user_followup')
    AND NOT EXISTS (SELECT 1 FROM vela.vocab_example e WHERE e.term=p.term
        AND e.session_id=p.session_id AND e.kind='user_followup');
UPDATE vela.vocab_practice p SET used_in_sentence=false
WHERE (term,session_id) IN (SELECT term,session_id FROM vela_order_ties WHERE kind IN ('user_first','user_after_cue'))
    AND NOT EXISTS (SELECT 1 FROM vela.vocab_example e WHERE e.term=p.term
        AND e.session_id=p.session_id AND e.kind IN ('user_first','user_after_cue'));

COMMIT;

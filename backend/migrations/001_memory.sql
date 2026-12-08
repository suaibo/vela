BEGIN;

CREATE SCHEMA vela;

-- A key identifies one changeable fact, e.g. speaking_practice/next_date.
-- NULL is an explicit withdrawal. Unknown and withdrawn facts cannot be recalled.
CREATE TABLE vela.fact_event (
    event_id uuid PRIMARY KEY,
    source_session_id uuid NOT NULL,
    fact_key text NOT NULL CHECK (btrim(fact_key) <> '' AND fact_key = btrim(fact_key)),
    effective_at timestamptz NOT NULL,
    fact_value text CHECK (btrim(fact_value) <> ''),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (fact_key, effective_at)
);

CREATE FUNCTION vela.record_fact(
    p_event_id uuid,
    p_source_session_id uuid,
    p_fact_key text,
    p_effective_at timestamptz,
    p_fact_value text
) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO vela.fact_event (event_id, source_session_id, fact_key, effective_at, fact_value)
    VALUES (p_event_id, p_source_session_id, p_fact_key, p_effective_at, p_fact_value)
    ON CONFLICT (event_id) DO NOTHING;

    IF NOT FOUND AND NOT EXISTS (
        SELECT 1 FROM vela.fact_event
        WHERE event_id = p_event_id
          AND source_session_id = p_source_session_id AND fact_key = p_fact_key
          AND effective_at = p_effective_at AND fact_value IS NOT DISTINCT FROM p_fact_value
    ) THEN
        RAISE EXCEPTION 'Conflicting payload for fact event %', p_event_id USING ERRCODE = '22000';
    END IF;
END;
$$;

CREATE FUNCTION vela.recall_fact(p_fact_key text, p_as_of timestamptz DEFAULT now())
RETURNS TABLE (fact_value text, source_session_id uuid, effective_at timestamptz)
LANGUAGE sql STABLE AS $$
    SELECT latest.fact_value, latest.source_session_id, latest.effective_at
    FROM (
        SELECT e.fact_value, e.source_session_id, e.effective_at
        FROM vela.fact_event e
        WHERE e.fact_key = p_fact_key AND e.effective_at <= p_as_of
        ORDER BY e.effective_at DESC
        LIMIT 1
    ) latest
    WHERE latest.fact_value IS NOT NULL;
$$;

COMMIT;

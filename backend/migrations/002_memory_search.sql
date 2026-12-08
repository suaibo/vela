BEGIN;

CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE vela.fact_embedding (
    event_id uuid PRIMARY KEY REFERENCES vela.fact_event(event_id) ON DELETE CASCADE,
    embedding vector(384) NOT NULL
);

-- Keep the latest revision even when its value is NULL. A withdrawal supplies
-- evidence for "no current plan" and must shadow every previous value.
CREATE FUNCTION vela.latest_revision(p_key text, p_at timestamptz)
RETURNS SETOF vela.fact_event
LANGUAGE sql STABLE AS $$
    SELECT e.* FROM vela.fact_event e
    WHERE e.fact_key = p_key AND e.effective_at <= p_at
    ORDER BY e.effective_at DESC LIMIT 1;
$$;

CREATE FUNCTION vela.partner_residence(p_owner text, p_at timestamptz)
RETURNS TABLE (partner text, partner_source uuid, city text, city_source uuid)
LANGUAGE sql STABLE AS $$
    SELECT p.fact_value, p.source_session_id, c.fact_value, c.source_session_id
    FROM vela.latest_revision(lower(trim(p_owner)) || '/practice_partner', p_at) p
    LEFT JOIN LATERAL vela.latest_revision(lower(trim(p.fact_value)) || '/home_city', p_at) c ON true;
$$;

COMMIT;

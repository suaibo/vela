BEGIN;
-- A forgotten fact leaves only the opaque operation ID to reject delayed retries.
CREATE TABLE vela.fact_creation (
    request_id uuid PRIMARY KEY,
    event_id uuid REFERENCES vela.fact_event ON DELETE SET NULL
);
COMMIT;

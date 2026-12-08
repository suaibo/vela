BEGIN;

CREATE TABLE vela.session_receipt (
    session_id uuid PRIMARY KEY,
    request_hash bytea NOT NULL,
    saved integer NOT NULL
);

COMMIT;

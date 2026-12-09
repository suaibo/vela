BEGIN;
CREATE TABLE vela.vocab_borrow (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id uuid NOT NULL REFERENCES vela.session_receipt ON DELETE CASCADE,
    offered_at timestamptz NOT NULL,
    fragment text NOT NULL CHECK (length(fragment) BETWEEN 1 AND 100),
    term text NOT NULL,
    saved boolean NOT NULL DEFAULT false,
    UNIQUE (session_id, term)
);
CREATE INDEX vocab_borrow_pending ON vela.vocab_borrow(offered_at DESC, id) WHERE NOT saved;
COMMIT;

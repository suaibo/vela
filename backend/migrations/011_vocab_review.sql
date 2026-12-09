BEGIN;

CREATE TABLE vela.vocab_review (
    term text REFERENCES vela.vocab_target ON DELETE CASCADE,
    review_id uuid NOT NULL,
    previous_review uuid,
    rating text NOT NULL CHECK (rating IN ('again', 'recalled')),
    step smallint NOT NULL CHECK (step BETWEEN 0 AND 5),
    reviewed_at timestamptz NOT NULL,
    due_at timestamptz NOT NULL CHECK (due_at > reviewed_at),
    PRIMARY KEY (term, review_id)
);
CREATE INDEX vocab_review_latest ON vela.vocab_review(term, reviewed_at DESC);

COMMIT;

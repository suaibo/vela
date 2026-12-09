BEGIN;

CREATE TABLE vela.vocab_target (
    term text PRIMARY KEY,
    meaning_zh text NOT NULL,
    phonetic text NOT NULL,
    example_en text NOT NULL,
    selected boolean NOT NULL,
    self_status text NOT NULL CHECK (self_status IN ('queued','spokenInChat','naturalized')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

COMMIT;

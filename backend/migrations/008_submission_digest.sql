BEGIN;

ALTER TABLE vela.session_receipt ADD COLUMN submission_digest bytea
    CHECK (octet_length(submission_digest) = 32);

COMMIT;

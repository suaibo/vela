BEGIN;

ALTER TABLE vela.vocab_example ADD COLUMN assistant_first boolean
    CHECK (assistant_first IS NULL OR kind='assistant_use');

COMMIT;

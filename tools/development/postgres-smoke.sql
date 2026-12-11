-- A disposable transaction probe. These tables belong to the Phase 0 smoke test.
CREATE TABLE probe_balance (
    character_id integer PRIMARY KEY,
    balance integer NOT NULL
);
CREATE TABLE probe_operation (
    character_id integer REFERENCES probe_balance,
    request_id text NOT NULL,
    PRIMARY KEY (character_id, request_id)
);
INSERT INTO probe_balance VALUES (1, 0);

PREPARE grant_once(integer, text, integer) AS
WITH operation AS (
    INSERT INTO probe_operation VALUES ($1, $2)
    ON CONFLICT DO NOTHING
    RETURNING character_id
)
UPDATE probe_balance
SET balance = balance + $3
FROM operation
WHERE probe_balance.character_id = operation.character_id;

BEGIN;
EXECUTE grant_once(1, 'first', 7);
COMMIT;

BEGIN;
EXECUTE grant_once(1, 'first', 7);
COMMIT;

BEGIN;
EXECUTE grant_once(1, 'rollback', 11);
ROLLBACK;

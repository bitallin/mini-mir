-- Phase 7: map transfers persist the destination map on each checkpoint and
-- settlement outcomes (portal transfer, boss contention, duel) are audited in
-- the same fenced transaction that commits the affected character state.
ALTER TABLE position_checkpoints ADD COLUMN map_id TEXT;

UPDATE position_checkpoints pc
SET map_id = c.map_id
FROM characters c
WHERE pc.realm_id = c.realm_id AND pc.character_id = c.character_id
  AND pc.map_id IS NULL;

CREATE TABLE settlement_audit (
    realm_id TEXT NOT NULL,
    settlement_id TEXT NOT NULL,
    map_id TEXT NOT NULL,
    instance_slot INTEGER NOT NULL CHECK (instance_slot >= 0),
    kind TEXT NOT NULL CHECK (length(kind) > 0 AND length(kind) <= 40),
    subject_id TEXT NOT NULL,
    target_id TEXT NOT NULL DEFAULT '',
    winner_id TEXT NOT NULL DEFAULT '',
    loser_id TEXT NOT NULL DEFAULT '',
    drop_id TEXT NOT NULL DEFAULT '',
    item_id TEXT NOT NULL DEFAULT '',
    detail JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (realm_id, settlement_id)
);

CREATE INDEX settlement_audit_map ON settlement_audit (realm_id, map_id, instance_slot, created_at);

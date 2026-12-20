ALTER TABLE characters ADD COLUMN combat_state JSONB;

ALTER TABLE position_checkpoints ADD COLUMN combat_state JSONB;

CREATE TABLE world_combat_state (
    realm_id TEXT NOT NULL,
    map_id TEXT NOT NULL,
    state JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (realm_id, map_id)
);

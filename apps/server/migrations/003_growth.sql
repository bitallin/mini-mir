ALTER TABLE characters ADD COLUMN progress_state JSONB;

ALTER TABLE position_checkpoints ADD COLUMN progress_state JSONB;

CREATE TABLE world_drop_state (
    realm_id TEXT NOT NULL,
    map_id TEXT NOT NULL,
    state JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (realm_id, map_id)
);

CREATE TABLE pickup_claims (
    realm_id TEXT NOT NULL,
    map_id TEXT NOT NULL,
    character_id TEXT NOT NULL,
    request_id TEXT NOT NULL,
    drop_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    committed_revision BIGINT NOT NULL CHECK (committed_revision > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (realm_id, character_id, request_id),
    UNIQUE (realm_id, map_id, drop_id),
    FOREIGN KEY (realm_id, character_id)
        REFERENCES characters (realm_id, character_id) ON DELETE CASCADE
);

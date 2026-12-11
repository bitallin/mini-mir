CREATE TABLE world_ownership (
    realm_id TEXT NOT NULL,
    map_id TEXT NOT NULL,
    epoch BIGINT NOT NULL CHECK (epoch > 0),
    PRIMARY KEY (realm_id, map_id)
);

CREATE TABLE characters (
    realm_id TEXT NOT NULL,
    character_id TEXT NOT NULL,
    resume_token_hash BYTEA NOT NULL UNIQUE,
    map_id TEXT NOT NULL,
    position_x DOUBLE PRECISION NOT NULL,
    position_z DOUBLE PRECISION NOT NULL,
    revision BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (realm_id, character_id)
);

CREATE TABLE position_checkpoints (
    realm_id TEXT NOT NULL,
    character_id TEXT NOT NULL,
    operation_id TEXT NOT NULL CHECK (length(operation_id) > 0),
    expected_revision BIGINT NOT NULL,
    position_x DOUBLE PRECISION NOT NULL,
    position_z DOUBLE PRECISION NOT NULL,
    committed_revision BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (realm_id, character_id, operation_id),
    FOREIGN KEY (realm_id, character_id)
        REFERENCES characters (realm_id, character_id) ON DELETE CASCADE
);

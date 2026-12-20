CREATE TABLE accounts (
    account_id UUID PRIMARY KEY,
    username TEXT NOT NULL,
    password_hash BYTEA NOT NULL,
    password_salt BYTEA NOT NULL,
    password_iterations INTEGER NOT NULL CHECK (password_iterations > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX accounts_username_unique ON accounts (lower(username));

CREATE TABLE account_sessions (
    token_hash BYTEA PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts (account_id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX account_sessions_account ON account_sessions (account_id);

-- Account-owned characters no longer need a client-generated resume token; local
-- technical identities keep using the nullable legacy column.
ALTER TABLE characters ALTER COLUMN resume_token_hash DROP NOT NULL;
ALTER TABLE characters ADD COLUMN account_id UUID REFERENCES accounts (account_id) ON DELETE CASCADE;
ALTER TABLE characters ADD COLUMN name TEXT;
ALTER TABLE characters ADD COLUMN name_key TEXT;
ALTER TABLE characters ADD COLUMN created_at TIMESTAMPTZ NOT NULL DEFAULT now();

CREATE UNIQUE INDEX characters_realm_name ON characters (realm_id, name_key)
    WHERE name_key IS NOT NULL;
CREATE INDEX characters_account ON characters (account_id, realm_id);

CREATE TABLE world_tickets (
    ticket_hash BYTEA PRIMARY KEY,
    realm_id TEXT NOT NULL,
    map_id TEXT NOT NULL,
    instance_slot INTEGER NOT NULL CHECK (instance_slot >= 0),
    account_id UUID NOT NULL REFERENCES accounts (account_id) ON DELETE CASCADE,
    character_id TEXT NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (realm_id, character_id)
        REFERENCES characters (realm_id, character_id) ON DELETE CASCADE
);

CREATE INDEX world_tickets_character ON world_tickets (realm_id, character_id);
CREATE INDEX world_tickets_expiry ON world_tickets (expires_at);

-- A realm runs map instances in slots; each slot owns its own world lock and
-- shared monster/drop state while characters and progress stay realm-wide.
ALTER TABLE world_ownership DROP CONSTRAINT world_ownership_pkey;
ALTER TABLE world_ownership ADD COLUMN instance_slot INTEGER NOT NULL DEFAULT 0 CHECK (instance_slot >= 0);
ALTER TABLE world_ownership ADD PRIMARY KEY (realm_id, map_id, instance_slot);

ALTER TABLE world_combat_state DROP CONSTRAINT world_combat_state_pkey;
ALTER TABLE world_combat_state ADD COLUMN instance_slot INTEGER NOT NULL DEFAULT 0 CHECK (instance_slot >= 0);
ALTER TABLE world_combat_state ADD PRIMARY KEY (realm_id, map_id, instance_slot);

ALTER TABLE world_drop_state DROP CONSTRAINT world_drop_state_pkey;
ALTER TABLE world_drop_state ADD COLUMN instance_slot INTEGER NOT NULL DEFAULT 0 CHECK (instance_slot >= 0);
ALTER TABLE world_drop_state ADD PRIMARY KEY (realm_id, map_id, instance_slot);

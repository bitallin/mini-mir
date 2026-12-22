-- Phase 8: a shared realm directory, realm-scoped operations permissions,
-- announcements, scheduled event windows and an idempotent operations audit.
-- Accounts stay global; characters and all gameplay state stay realm-scoped.
CREATE TABLE realms (
    realm_id TEXT PRIMARY KEY CHECK (length(realm_id) BETWEEN 1 AND 64),
    display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 64),
    status TEXT NOT NULL CHECK (status IN ('open', 'maintenance')),
    api_base TEXT NOT NULL CHECK (length(api_base) BETWEEN 1 AND 256),
    map_id TEXT NOT NULL CHECK (length(map_id) BETWEEN 1 AND 64),
    content_version TEXT NOT NULL CHECK (length(content_version) = 64),
    map_instances INTEGER NOT NULL CHECK (map_instances BETWEEN 1 AND 8),
    max_players_per_map INTEGER NOT NULL CHECK (max_players_per_map > 0),
    players_online INTEGER NOT NULL DEFAULT 0 CHECK (players_online >= 0),
    heartbeat_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE ops_accounts (
    operator_id UUID PRIMARY KEY,
    username TEXT NOT NULL,
    username_key TEXT NOT NULL UNIQUE,
    password_hash BYTEA NOT NULL,
    password_salt BYTEA NOT NULL,
    password_iterations INTEGER NOT NULL CHECK (password_iterations > 0),
    role TEXT NOT NULL CHECK (role IN ('viewer', 'operator', 'admin')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE ops_realm_grants (
    operator_id UUID NOT NULL REFERENCES ops_accounts (operator_id) ON DELETE CASCADE,
    realm_id TEXT NOT NULL REFERENCES realms (realm_id) ON DELETE CASCADE,
    PRIMARY KEY (operator_id, realm_id)
);

CREATE TABLE ops_sessions (
    token_hash BYTEA PRIMARY KEY,
    operator_id UUID NOT NULL REFERENCES ops_accounts (operator_id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX ops_sessions_operator ON ops_sessions (operator_id);
CREATE INDEX ops_sessions_expiry ON ops_sessions (expires_at);

CREATE TABLE announcements (
    realm_id TEXT NOT NULL REFERENCES realms (realm_id) ON DELETE CASCADE,
    announcement_id UUID PRIMARY KEY,
    text TEXT NOT NULL CHECK (length(text) BETWEEN 1 AND 80),
    kind TEXT NOT NULL DEFAULT 'normal' CHECK (kind IN ('normal', 'urgent')),
    status TEXT NOT NULL CHECK (status IN ('active', 'revoked')),
    created_by UUID NOT NULL REFERENCES ops_accounts (operator_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ,
    revoked_by UUID
);

CREATE INDEX announcements_active ON announcements (realm_id, status, expires_at, created_at DESC);

CREATE TABLE realm_events (
    realm_id TEXT NOT NULL REFERENCES realms (realm_id) ON DELETE CASCADE,
    event_id TEXT NOT NULL CHECK (length(event_id) BETWEEN 1 AND 64),
    status TEXT NOT NULL CHECK (status IN ('active', 'stopped')),
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL,
    updated_by UUID NOT NULL REFERENCES ops_accounts (operator_id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    revision BIGINT NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (realm_id, event_id),
    CHECK (ends_at > starts_at)
);

CREATE TABLE ops_requests (
    operator_id UUID NOT NULL REFERENCES ops_accounts (operator_id) ON DELETE CASCADE,
    request_id TEXT NOT NULL CHECK (length(request_id) BETWEEN 8 AND 64),
    realm_id TEXT NOT NULL,
    action TEXT NOT NULL CHECK (length(action) BETWEEN 1 AND 40),
    payload_hash TEXT NOT NULL CHECK (length(payload_hash) = 64),
    result JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (operator_id, request_id)
);

CREATE TABLE ops_audit (
    audit_id BIGSERIAL PRIMARY KEY,
    realm_id TEXT NOT NULL,
    operator_id UUID NOT NULL,
    operator_username TEXT NOT NULL,
    action TEXT NOT NULL CHECK (length(action) BETWEEN 1 AND 40),
    target_id TEXT NOT NULL DEFAULT '',
    request_id TEXT NOT NULL DEFAULT '',
    detail JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX ops_audit_realm ON ops_audit (realm_id, created_at DESC, audit_id DESC);

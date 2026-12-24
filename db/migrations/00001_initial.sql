-- +goose Up
CREATE TABLE users (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    google_sub text NOT NULL UNIQUE CHECK (btrim(google_sub) <> ''),
    email text NOT NULL,
    display_name text NOT NULL,
    avatar_url text,
    status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE auth_sessions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES users(id),
    token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) > 0),
    expires_at timestamptz NOT NULL CHECK (expires_at > created_at),
    revoked_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX auth_sessions_user_idx ON auth_sessions (user_id);
CREATE INDEX auth_sessions_expiry_idx ON auth_sessions (expires_at);

CREATE TABLE destinations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES users(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    platform text NOT NULL DEFAULT 'youtube' CHECK (platform = 'youtube'),
    stream_key_ciphertext bytea NOT NULL CHECK (octet_length(stream_key_ciphertext) > 0),
    key_version integer NOT NULL CHECK (key_version > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    deleted_at timestamptz,
    UNIQUE (user_id, id)
);

CREATE TABLE streams (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES users(id),
    destination_id uuid NOT NULL,
    name text NOT NULL CHECK (btrim(name) <> ''),
    profile text NOT NULL DEFAULT 'standard' CHECK (profile IN ('standard', 'pro')),
    enabled boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    deleted_at timestamptz,
    UNIQUE (user_id, id),
    FOREIGN KEY (user_id, destination_id) REFERENCES destinations(user_id, id)
);

CREATE TABLE stream_keys (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    stream_id uuid NOT NULL REFERENCES streams(id),
    key_hash bytea NOT NULL UNIQUE CHECK (octet_length(key_hash) > 0),
    key_prefix text NOT NULL,
    last_used_at timestamptz,
    revoked_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (stream_id, id)
);
CREATE UNIQUE INDEX stream_keys_one_active ON stream_keys (stream_id) WHERE revoked_at IS NULL;

CREATE TABLE stream_sessions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    stream_id uuid NOT NULL,
    stream_key_id uuid NOT NULL,
    destination_id uuid NOT NULL,
    worker_id text,
    source_id text NOT NULL CHECK (btrim(source_id) <> ''),
    profile text NOT NULL CHECK (profile IN ('standard', 'pro')),
    status text NOT NULL DEFAULT 'reserved' CHECK (
        status IN ('reserved','starting','live','reconnecting','stopping','ended','failed')
    ),
    input_width integer CHECK (input_width > 0),
    input_height integer CHECK (input_height > 0),
    input_fps numeric(6,3) CHECK (input_fps > 0),
    output_width integer CHECK (output_width > 0),
    output_height integer CHECK (output_height > 0),
    output_fps numeric(6,3) CHECK (output_fps > 0),
    reserved_until timestamptz,
    started_at timestamptz,
    disconnected_at timestamptz,
    ended_at timestamptz,
    end_reason text,
    stats jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(stats) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (user_id, stream_id) REFERENCES streams(user_id, id),
    FOREIGN KEY (user_id, destination_id) REFERENCES destinations(user_id, id),
    FOREIGN KEY (stream_id, stream_key_id) REFERENCES stream_keys(stream_id, id),
    CHECK ((status IN ('ended', 'failed')) = (ended_at IS NOT NULL)),
    CHECK (status <> 'reserved' OR reserved_until IS NOT NULL),
    CHECK (status <> 'live' OR started_at IS NOT NULL),
    CHECK (status <> 'reconnecting' OR disconnected_at IS NOT NULL)
);

-- Also count pending admission, reconnect grace and shutdown against the quota.
CREATE UNIQUE INDEX stream_sessions_one_open ON stream_sessions (user_id) WHERE ended_at IS NULL;
CREATE INDEX stream_sessions_history_idx ON stream_sessions (user_id, created_at DESC);
CREATE INDEX stream_sessions_worker_idx ON stream_sessions (worker_id) WHERE ended_at IS NULL;

-- +goose Down
DROP TABLE stream_sessions;
DROP TABLE stream_keys;
DROP TABLE streams;
DROP TABLE destinations;
DROP TABLE auth_sessions;
DROP TABLE users;

-- name: CreateStreamKey :one
INSERT INTO stream_keys (stream_id, key_hash, key_prefix)
SELECT s.id, sqlc.arg(key_hash), sqlc.arg(key_prefix) FROM streams s
WHERE s.user_id = $1 AND s.id = sqlc.arg(stream_id) AND s.deleted_at IS NULL
RETURNING id;

-- name: RevokeStreamKey :execrows
UPDATE stream_keys k SET revoked_at = now() FROM streams s
WHERE s.user_id = $1 AND k.stream_id = s.id AND k.id = $2 AND k.revoked_at IS NULL;

-- name: CreateDestination :one
INSERT INTO destinations (user_id, name, stream_key_ciphertext, key_version)
VALUES ($1, $2, $3, $4)
RETURNING id;

-- name: ListDestinations :many
SELECT id, name, platform FROM destinations
WHERE user_id = $1 AND deleted_at IS NULL ORDER BY created_at, id;

-- name: GetAssignedDestination :one
SELECT d.platform, d.stream_key_ciphertext, d.key_version
FROM stream_sessions ss JOIN destinations d ON ss.destination_id = d.id
WHERE ss.id = $1 AND ss.worker_id = $2 AND ss.status = 'starting'
  AND d.deleted_at IS NULL;

-- name: UpdateDestinationKey :execrows
UPDATE destinations SET stream_key_ciphertext = $3, key_version = $4, updated_at = now()
WHERE user_id = $1 AND id = $2 AND deleted_at IS NULL;

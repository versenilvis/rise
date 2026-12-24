-- name: CreateStream :one
INSERT INTO streams (user_id, destination_id, name)
SELECT d.user_id, d.id, sqlc.arg(name) FROM destinations d
WHERE d.user_id = $1 AND d.id = sqlc.arg(destination_id) AND d.deleted_at IS NULL
RETURNING *;

-- name: GetStream :one
SELECT * FROM streams WHERE user_id = $1 AND id = $2 AND deleted_at IS NULL;

-- name: ListStreams :many
SELECT * FROM streams WHERE user_id = $1 AND deleted_at IS NULL
ORDER BY created_at, id;

-- name: SetStreamEnabled :execrows
UPDATE streams SET enabled = $3, updated_at = now()
WHERE user_id = $1 AND id = $2 AND deleted_at IS NULL;

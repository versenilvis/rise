-- name: UpsertGoogleUser :one
INSERT INTO users (google_sub, email, display_name, avatar_url)
VALUES ($1, $2, $3, $4)
ON CONFLICT (google_sub) DO UPDATE
SET email = excluded.email, display_name = excluded.display_name,
    avatar_url = excluded.avatar_url, updated_at = now()
RETURNING *;

-- name: GetUser :one
SELECT * FROM users WHERE id = $1;

-- name: SuspendUser :execrows
UPDATE users SET status = 'suspended', updated_at = now()
WHERE id = $1 AND status = 'active';

-- name: CreateAuthSession :one
INSERT INTO auth_sessions (user_id, token_hash, expires_at)
VALUES ($1, $2, $3)
RETURNING id;

-- name: GetAuthenticatedUser :one
SELECT u.* FROM users u JOIN auth_sessions a ON a.user_id = u.id
WHERE a.token_hash = $1 AND a.revoked_at IS NULL
  AND a.expires_at > now() AND u.status = 'active';

-- name: RevokeAuthSession :execrows
UPDATE auth_sessions SET revoked_at = now()
WHERE token_hash = $1 AND revoked_at IS NULL;

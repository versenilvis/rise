-- name: ReserveSession :one
-- Only an identical publish attempt can reuse an unexpired reservation.
WITH eligible AS (
    SELECT s.user_id, s.id AS stream_id, k.id AS stream_key_id, s.destination_id, s.profile
    FROM stream_keys k
    JOIN streams s ON s.id = k.stream_id
    JOIN users u ON u.id = s.user_id
    JOIN destinations d ON d.id = s.destination_id
    WHERE k.key_hash = sqlc.arg(key_hash) AND k.revoked_at IS NULL
      AND u.status = 'active' AND s.enabled AND s.profile = 'standard'
      AND s.deleted_at IS NULL AND d.deleted_at IS NULL
    FOR SHARE OF s, u, d FOR UPDATE OF k
), reservation AS (
    INSERT INTO stream_sessions AS ss
        (user_id, stream_id, stream_key_id, destination_id, profile, source_id, reserved_until)
    SELECT user_id, stream_id, stream_key_id, destination_id, profile, sqlc.arg(source_id),
           now() + interval '15 seconds'
    FROM eligible
    ON CONFLICT (user_id) WHERE ended_at IS NULL DO UPDATE SET updated_at = now()
    WHERE ss.status = 'reserved' AND ss.source_id = excluded.source_id
      AND ss.stream_key_id = excluded.stream_key_id AND ss.reserved_until > now()
    RETURNING ss.*
), touch_key AS (
    UPDATE stream_keys SET last_used_at = now()
    WHERE id IN (SELECT stream_key_id FROM reservation)
)
SELECT * FROM reservation;

-- name: ExpireReservations :execrows
UPDATE stream_sessions SET status = 'failed', ended_at = now(),
    end_reason = 'reservation_timeout', updated_at = now()
WHERE status = 'reserved' AND reserved_until <= now();

-- name: StartSession :execrows
UPDATE stream_sessions SET status = 'starting', worker_id = $3, updated_at = now()
WHERE id = $1 AND source_id = $2 AND status = 'reserved' AND reserved_until > now();

-- name: MarkSessionLive :execrows
UPDATE stream_sessions SET status = 'live', started_at = now(), updated_at = now(),
    input_width = $3, input_height = $4, input_fps = $5,
    output_width = $6, output_height = $7, output_fps = $8
WHERE id = $1 AND worker_id = $2 AND status = 'starting';

-- name: DisconnectSession :execrows
UPDATE stream_sessions SET status = 'reconnecting', disconnected_at = now(), updated_at = now()
WHERE id = $1 AND source_id = $2 AND status = 'live';

-- name: ResumeSession :execrows
UPDATE stream_sessions ss SET status = 'live', source_id = sqlc.arg(new_source_id),
    disconnected_at = NULL, updated_at = now()
FROM stream_keys k
JOIN streams s ON s.id = k.stream_id
JOIN users u ON u.id = s.user_id
WHERE ss.id = sqlc.arg(session_id) AND ss.status = 'reconnecting'
  AND ss.source_id = sqlc.arg(previous_source_id)
  AND ss.disconnected_at > now() - interval '30 seconds'
  AND ss.stream_key_id = k.id AND k.key_hash = sqlc.arg(key_hash) AND k.revoked_at IS NULL
  AND s.enabled AND s.deleted_at IS NULL AND u.status = 'active';

-- name: RequestStop :execrows
UPDATE stream_sessions SET status = 'stopping', updated_at = now()
WHERE user_id = $1 AND id = $2 AND ended_at IS NULL AND status <> 'stopping';

-- name: FinishSession :execrows
UPDATE stream_sessions SET status = CASE WHEN sqlc.arg(failed)::boolean THEN 'failed' ELSE 'ended' END,
    end_reason = sqlc.arg(reason), ended_at = now(), updated_at = now(), stats = sqlc.arg(stats)
WHERE id = sqlc.arg(session_id) AND ended_at IS NULL
  AND (status = 'stopping' OR sqlc.arg(failed)::boolean);

-- name: ListWorkerSessions :many
SELECT * FROM stream_sessions WHERE worker_id = $1 AND ended_at IS NULL;

-- name: GetOpenSession :one
SELECT * FROM stream_sessions WHERE user_id = $1 AND ended_at IS NULL;

-- name: ListSessionHistory :many
SELECT * FROM stream_sessions WHERE user_id = $1 AND ended_at IS NOT NULL
ORDER BY created_at DESC, id LIMIT $2;

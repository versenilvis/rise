package postgres_test

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/AtomSeeds/rise/internal/api/postgres/sqlc"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

func check(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func TestSessionLifecycle(t *testing.T) {
	dsn := os.Getenv("RISE_TEST_DSN")
	if dsn == "" {
		t.Skip("run just test-db against a disposable database")
	}
	ctx, cancel := context.WithTimeout(t.Context(), 20*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, dsn)
	check(t, err)
	defer pool.Close()
	q := sqlc.New(pool)

	user, err := q.UpsertGoogleUser(ctx, sqlc.UpsertGoogleUserParams{GoogleSub: "test-owner", Email: "owner@example.invalid", DisplayName: "Owner"})
	check(t, err)
	other, err := q.UpsertGoogleUser(ctx, sqlc.UpsertGoogleUserParams{GoogleSub: "test-other", Email: "other@example.invalid", DisplayName: "Other"})
	check(t, err)

	token := []byte("test-digest")
	_, err = q.CreateAuthSession(ctx, sqlc.CreateAuthSessionParams{UserID: user.ID, TokenHash: token,
		ExpiresAt: pgtype.Timestamptz{Time: time.Now().Add(time.Hour), Valid: true}})
	check(t, err)
	_, err = q.GetAuthenticatedUser(ctx, token)
	check(t, err)
	_, err = q.RevokeAuthSession(ctx, token)
	check(t, err)
	if _, err := q.GetAuthenticatedUser(ctx, token); !errors.Is(err, pgx.ErrNoRows) {
		t.Fatalf("revoked login: %v", err)
	}

	dest, err := q.CreateDestination(ctx, sqlc.CreateDestinationParams{UserID: user.ID, Name: "YouTube", StreamKeyCiphertext: []byte("fixture"), KeyVersion: 1})
	check(t, err)
	_, err = q.CreateStream(ctx, sqlc.CreateStreamParams{UserID: other.ID, DestinationID: dest, Name: "foreign"})
	if !errors.Is(err, pgx.ErrNoRows) {
		t.Fatalf("foreign destination: %v", err)
	}

	var attempts []sqlc.ReserveSessionParams
	for _, name := range []string{"first", "second"} {
		stream, err := q.CreateStream(ctx, sqlc.CreateStreamParams{UserID: user.ID, DestinationID: dest, Name: name})
		check(t, err)
		key := sqlc.CreateStreamKeyParams{UserID: user.ID, StreamID: stream.ID, KeyHash: []byte(name), KeyPrefix: name}
		_, err = q.CreateStreamKey(ctx, key)
		check(t, err)
		key.KeyHash = []byte("duplicate")
		_, err = q.CreateStreamKey(ctx, key)
		var dbErr *pgconn.PgError
		if !errors.As(err, &dbErr) || dbErr.ConstraintName != "stream_keys_one_active" {
			t.Fatalf("second key: %v", err)
		}
		attempts = append(attempts, sqlc.ReserveSessionParams{KeyHash: []byte(name), SourceID: name})
	}

	// Use separate connections so both publishers can contend for the user's slot.
	start := make(chan struct{})
	results := make(chan error, len(attempts))
	for _, attempt := range attempts {
		conn, err := pool.Acquire(ctx)
		check(t, err)
		go func() {
			defer conn.Release()
			<-start
			_, err := sqlc.New(conn).ReserveSession(ctx, attempt)
			results <- err
		}()
	}
	close(start)
	wins := 0
	for range attempts {
		if err := <-results; err == nil {
			wins++
		} else if !errors.Is(err, pgx.ErrNoRows) {
			t.Fatal(err)
		}
	}
	if wins != 1 {
		t.Fatalf("got %d accepted publishers", wins)
	}
	session, err := q.GetOpenSession(ctx, user.ID)
	check(t, err)
	winner, loser := attempts[0], attempts[1]
	if session.SourceID != winner.SourceID {
		winner, loser = loser, winner
	}
	retry, err := q.ReserveSession(ctx, winner)
	check(t, err)
	if retry.ID != session.ID {
		t.Fatal("retry created a different session")
	}

	worker := pgtype.Text{String: "worker-01", Valid: true}
	updated := func(n int64, err error) {
		t.Helper()
		check(t, err)
		if n != 1 {
			t.Fatalf("expected one transition, got %d", n)
		}
	}
	updated(q.StartSession(ctx, sqlc.StartSessionParams{ID: session.ID, SourceID: winner.SourceID, WorkerID: worker}))
	_, err = q.GetAssignedDestination(ctx, sqlc.GetAssignedDestinationParams{ID: session.ID, WorkerID: worker})
	check(t, err)
	updated(q.MarkSessionLive(ctx, sqlc.MarkSessionLiveParams{ID: session.ID, WorkerID: worker}))
	disconnect := sqlc.DisconnectSessionParams{ID: session.ID, SourceID: winner.SourceID}
	updated(q.DisconnectSession(ctx, disconnect))
	updated(q.ResumeSession(ctx, sqlc.ResumeSessionParams{SessionID: session.ID, PreviousSourceID: winner.SourceID, NewSourceID: "new", KeyHash: winner.KeyHash}))
	n, err := q.DisconnectSession(ctx, disconnect)
	check(t, err)
	if n != 0 {
		t.Fatal("stale disconnect accepted")
	}
	updated(q.RequestStop(ctx, sqlc.RequestStopParams{UserID: user.ID, ID: session.ID}))
	if _, err := q.ReserveSession(ctx, loser); !errors.Is(err, pgx.ErrNoRows) {
		t.Fatalf("slot released before cleanup: %v", err)
	}
	updated(q.FinishSession(ctx, sqlc.FinishSessionParams{SessionID: session.ID, Stats: []byte("{}")}))
	updated(q.RevokeStreamKey(ctx, sqlc.RevokeStreamKeyParams{UserID: user.ID, ID: session.StreamKeyID}))
	if _, err := q.ReserveSession(ctx, winner); !errors.Is(err, pgx.ErrNoRows) {
		t.Fatalf("revoked key: %v", err)
	}
	_, err = q.ReserveSession(ctx, loser)
	check(t, err)
}

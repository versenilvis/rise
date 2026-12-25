package postgres

import (
	"context"
	"fmt"
	"net"
	"net/url"
	"strconv"

	"github.com/AtomSeeds/rise/internal/config"
	"github.com/jackc/pgx/v5/pgxpool"
)

func Open(ctx context.Context, cfg config.APIConfig) (*pgxpool.Pool, error) {
	endpoint := url.URL{
		Scheme: "postgres",
		Host:   net.JoinHostPort(cfg.PostgresHost, strconv.Itoa(int(cfg.PostgresPort))),
		User:   url.User("rise"),
		Path:   "/rise",
	}
	opts, err := pgxpool.ParseConfig(endpoint.String())
	if err != nil {
		return nil, fmt.Errorf("parse database configuration: %w", err)
	}
	opts.ConnConfig.Password = cfg.PostgresPassword
	pool, err := pgxpool.NewWithConfig(ctx, opts)
	if err != nil {
		return nil, fmt.Errorf("create database pool: %w", err)
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("ping PostgreSQL: %w", err)
	}
	return pool, nil
}

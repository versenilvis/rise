package config

import (
	"net"
	"strconv"
)

type APIConfig struct {
	HTTP     HTTPConfig
	GRPC     ControlConfig
	Postgres PostgresConfig
}

type HTTPConfig struct {
	Address string
}

func LoadAPI() (APIConfig, error) {
	postgres, err := loadPostgres()
	if err != nil {
		return APIConfig{}, err
	}
	control, err := loadControl("RISE_GRPC_ADDR")
	if err != nil {
		return APIConfig{}, err
	}
	http, err := loadHTTP()
	if err != nil {
		return APIConfig{}, err
	}
	return APIConfig{HTTP: http, GRPC: control, Postgres: postgres}, nil
}

func loadHTTP() (HTTPConfig, error) {
	host, err := envHost("RISE_HTTP_HOST", "127.0.0.1")
	if err != nil {
		return HTTPConfig{}, err
	}
	port, err := envPort("RISE_HTTP_PORT", 8080)
	if err != nil {
		return HTTPConfig{}, err
	}
	return HTTPConfig{Address: net.JoinHostPort(host, strconv.Itoa(int(port)))}, nil
}

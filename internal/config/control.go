package config

import (
	"fmt"
	"net"
	"strings"
)

// ControlConfig describes the API listener or the worker's dial target.
type ControlConfig struct {
	Address  string
	WorkerID string
	Token    string `json:"-"`
}

func loadControl(addressVar string) (ControlConfig, error) {
	id, err := required("RISE_WORKER_ID")
	if err != nil {
		return ControlConfig{}, err
	}
	token, err := required("RISE_WORKER_TOKEN")
	if err != nil {
		return ControlConfig{}, err
	}
	address := env(addressVar, "127.0.0.1:9090")
	host, port, err := net.SplitHostPort(address)
	if err != nil || strings.ContainsAny(host, " \t\r\n/") || (host == "" && addressVar == "RISE_CONTROL_ADDR") {
		return ControlConfig{}, fmt.Errorf("%s must be a host:port address", addressVar)
	}
	if _, err := parsePort(addressVar, port); err != nil {
		return ControlConfig{}, err
	}
	return ControlConfig{Address: address, WorkerID: id, Token: token}, nil
}

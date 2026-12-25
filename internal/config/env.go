// Package config validates environment variables at process startup.
package config

import (
	"fmt"
	"net"
	"os"
	"strconv"
	"strings"
)

func env(name, fallback string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return fallback
}

func required(name string) (string, error) {
	value := os.Getenv(name)
	if strings.TrimSpace(value) == "" {
		return "", fmt.Errorf("%s is required", name)
	}
	return value, nil
}

func parsePort(name, value string) (uint16, error) {
	port, err := strconv.ParseUint(value, 10, 16)
	if err != nil || port == 0 {
		return 0, fmt.Errorf("%s must be between 1 and 65535", name)
	}
	return uint16(port), nil
}

func envPort(name string, fallback uint16) (uint16, error) {
	raw := os.Getenv(name)
	if raw == "" {
		return fallback, nil
	}
	return parsePort(name, raw)
}

func envHost(name, fallback string) (string, error) {
	host := env(name, fallback)
	if strings.ContainsAny(host, " \t\r\n/[]") || (strings.Contains(host, ":") && net.ParseIP(host) == nil) {
		return "", fmt.Errorf("%s must be a hostname or IP without a port", name)
	}
	return host, nil
}

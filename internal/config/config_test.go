package config

import (
	"strings"
	"testing"
)

func setTestEnv(t *testing.T) {
	t.Helper()
	for _, name := range []string{"POSTGRES_HOST", "POSTGRES_PORT", "RISE_HTTP_HOST", "RISE_HTTP_PORT", "RISE_GRPC_ADDR", "RISE_CONTROL_ADDR"} {
		t.Setenv(name, "")
	}
	t.Setenv("POSTGRES_PASSWORD", "example-password")
	t.Setenv("RISE_WORKER_ID", "worker-01")
	t.Setenv("RISE_WORKER_TOKEN", "example-token")
}

func TestRequiredVariables(t *testing.T) {
	setTestEnv(t)
	for _, name := range []string{"POSTGRES_PASSWORD", "RISE_WORKER_ID", "RISE_WORKER_TOKEN"} {
		t.Run(name, func(t *testing.T) {
			for _, value := range []string{"", "  "} {
				t.Setenv(name, value)
				_, apiErr := LoadAPI()
				_, workerErr := LoadWorker()
				check := func(service string, err error, required bool) {
					t.Helper()
					if required && (err == nil || !strings.Contains(err.Error(), name)) {
						t.Errorf("%s should report missing %s, got %v", service, name, err)
					}
					if !required && err != nil {
						t.Errorf("%s should ignore %s, got %v", service, name, err)
					}
				}
				check("api", apiErr, true)
				check("worker", workerErr, name != "POSTGRES_PASSWORD")
			}
		})
	}
}

func TestPostgresPort(t *testing.T) {
	setTestEnv(t)
	for _, port := range []string{"0", "65536", "invalid"} {
		t.Setenv("POSTGRES_PORT", port)
		if _, err := LoadAPI(); err == nil {
			t.Errorf("accepted invalid port %q", port)
		}
	}
}

func TestServiceConfig(t *testing.T) {
	setTestEnv(t)
	api, err := LoadAPI()
	if err != nil {
		t.Fatal(err)
	}
	worker, err := LoadWorker()
	if err != nil {
		t.Fatal(err)
	}
	if api.HTTP.Address != "127.0.0.1:8080" || api.Postgres.Host != "127.0.0.1" || api.Postgres.Port != 15432 ||
		api.GRPC.Address != "127.0.0.1:9090" || worker.Control != api.GRPC {
		t.Fatal("unexpected local defaults")
	}

	t.Setenv("POSTGRES_HOST", "postgres")
	t.Setenv("POSTGRES_PORT", "5432")
	t.Setenv("RISE_HTTP_HOST", "::1")
	t.Setenv("RISE_HTTP_PORT", "8081")
	t.Setenv("RISE_GRPC_ADDR", ":9091")
	t.Setenv("RISE_CONTROL_ADDR", "api:9091")
	api, err = LoadAPI()
	if err != nil {
		t.Fatal(err)
	}
	worker, err = LoadWorker()
	if err != nil {
		t.Fatal(err)
	}
	if api.Postgres.Host != "postgres" || api.Postgres.Port != 5432 || api.HTTP.Address != "[::1]:8081" ||
		api.GRPC.Address != ":9091" || worker.Control.Address != "api:9091" {
		t.Fatal("environment overrides not applied")
	}
}

func TestInvalidServiceSettings(t *testing.T) {
	setTestEnv(t)
	for name, value := range map[string]string{
		"POSTGRES_HOST":     "db:5432",
		"RISE_HTTP_HOST":    "http://localhost",
		"RISE_HTTP_PORT":    "65536",
		"RISE_GRPC_ADDR":    "localhost:bad",
		"RISE_CONTROL_ADDR": ":9090",
	} {
		t.Run(name, func(t *testing.T) {
			t.Setenv(name, value)
			_, apiErr := LoadAPI()
			_, workerErr := LoadWorker()
			wantError, other := apiErr, workerErr
			if name == "RISE_CONTROL_ADDR" {
				wantError, other = workerErr, apiErr
			}
			if wantError == nil || !strings.Contains(wantError.Error(), name) {
				t.Errorf("expected error naming %s, got %v", name, wantError)
			}
			if other != nil {
				t.Errorf("unrelated process failed: %v", other)
			}
		})
	}
}

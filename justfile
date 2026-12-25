export PATH := env("PATH") + ":" + env("HOME") + "/go/bin"
set shell := ["bash", "-o", "pipefail", "-c"]
set dotenv-load := true
set dotenv-filename := ".env"

# Keep non-interactive output plain and preserve command failures.
prefix := '''
awk -v label="$label" -v color="$color" '
    BEGIN { if (ENVIRON["NO_COLOR"] == "" && system("test -t 1") == 0) {
        tint = sprintf("\033[1;%sm", color)
        reset = "\033[0m"
    } }
    $0 == "Building..." && builds++ > 0 { $0 = "Rebuilding..." }
    NF { printf "%s %s%-8s%s │ %s\n", strftime("[%H:%M:%S]"), tint, label, reset, $0; fflush() }
'
'''

default:
    @just --list

# Start local infrastructure without a GPU.
infra: certs
    @cmd=(docker compose --progress quiet up -d --wait postgres mediamtx); \
      if [[ -t 1 && -z "${NO_COLOR:-}" ]] && command -v gum >/dev/null; then \
        gum spin --show-error --title "Starting PostgreSQL · MediaMTX" -- "${cmd[@]}"; \
      else "${cmd[@]}"; fi
    @label=INFRA color=34; echo 'PostgreSQL · MediaMTX' | {{prefix}}

# Start infrastructure, then watch both Go services on the host.
dev: infra certs watch

[parallel]
watch: watch-api watch-worker

watch-api: certs
    @label=API color=36; if [[ -t 1 ]]; then export RISE_LOG_COLOR=1; fi; air -c .air.api.toml 2>&1 | {{prefix}}

watch-worker: certs
    @label=WORKER color=35; air -c .air.worker.toml 2>&1 | {{prefix}}

lint:
    golangci-lint run

spell:
    typos

# Build and run both Go entry points with their dependencies.
up: certs
    RISE_LOCAL_UID=$(id -u) docker compose --profile app up -d --build

down:
    docker compose --profile app down

ps:
    docker compose --profile app ps -a

logs *services:
    docker compose --profile app logs -f {{services}}

db-shell:
    docker compose exec postgres psql -U rise -d rise

build: api worker

api:
    CGO_ENABLED=0 go build -o bin/rise-api ./cmd/api

worker:
    go build -o bin/rise-worker ./cmd/worker

test:
    go test ./...
    go vet ./...
    docker compose --profile app config -q

# Check the CPU worker image without a live source.
check-media:
    docker compose build worker
    docker compose run -T --rm --no-deps --entrypoint sh worker -ec 'for element in rtspsrc rtph264depay rtpmp4gdepay h264parse aacparse flvmux rtmp2sink; do gst-inspect-1.0 "$element" >/dev/null; done'

# Local PostgreSQL tools use the same credentials as Compose.
[private]
_goose command:
    @PGPASSWORD="${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD in .env}" goose -dir db/migrations postgres "host=${POSTGRES_HOST:-127.0.0.1} port=${POSTGRES_PORT:-15432} user=rise dbname=rise sslmode=disable" {{command}}

migrate: (_goose "up")

db-status: (_goose "status")

[confirm("Roll back the last migration? Rolling back the initial schema deletes all application data.")]
rollback: (_goose "down")

migration name:
    goose -dir db/migrations -s create {{quote(name)}} sql

generate:
    sqlc generate

# Exercise migrations and queries in a disposable database on local Compose.
test-db: infra
    #!/usr/bin/env bash
    set -euo pipefail
    export PGPASSWORD="${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD in .env}"
    db="rise_test_${BASHPID}"
    export RISE_TEST_DSN="host=127.0.0.1 port=${POSTGRES_PORT:-15432} user=rise dbname=$db sslmode=disable"
    docker compose exec -T postgres createdb -U rise "$db"
    trap 'docker compose exec -T postgres dropdb -U rise "$db"' EXIT
    for step in up down up; do
        goose -dir db/migrations postgres "$RISE_TEST_DSN" "$step"
    done
    go test -count=1 -v ./internal/api/postgres

# Generate the Go client and server from the shared gRPC contract.
proto:
    protoc --go_out=. --go_opt=paths=source_relative --go-grpc_out=. --go-grpc_opt=paths=source_relative internal/contract/worker.proto

# Keep local TLS material outside the source tree watched by Air.
certs: (_cert "api") (_cert "mediamtx")

[private]
_cert service:
    @mkdir -p -m 700 .local/tls
    @if [[ ! -e .local/tls/{{service}}.key && ! -e .local/tls/{{service}}.crt ]]; then \
        openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 365 \
          -subj '/CN=rise-local' -addext 'subjectAltName=DNS:{{service}},DNS:localhost,IP:127.0.0.1' \
          -keyout .local/tls/{{service}}.key -out .local/tls/{{service}}.crt; \
      fi
    @test -s .local/tls/{{service}}.key && openssl x509 -in .local/tls/{{service}}.crt -noout -checkend 0 >/dev/null || { echo "Missing or expired local TLS credentials" >&2; exit 1; }

# Check the live OBS input over RTSP/TCP. Requires ffprobe and jq.
check-ingest:
    @timeout 20s ffprobe -v error -rtsp_transport tcp -timeout 5000000 \
        -read_intervals '%+3' -count_packets -show_entries stream=codec_name,width,height,avg_frame_rate,sample_rate,channels,nb_read_packets \
        -of json "rtsp://127.0.0.1:${RTSP_PORT:-8554}/live/test" | \
      jq -er '(.streams // []) | map(select((.nb_read_packets | tonumber?) > 0)) | \
        if any(.[]; .codec_name == "h264" and .width == 1280 and .height == 720 and .avg_frame_rate == "30/1") and \
           any(.[]; .codec_name == "aac" and .sample_rate == "48000" and .channels == 2) \
        then "H.264 1280×720 30 fps · AAC 48 kHz stereo · RTSP/TCP" \
        else error("Expected live H.264 720p30 and stereo AAC 48 kHz, received \(.)") end'

export PATH := env("PATH") + ":" + env("HOME") + "/go/bin"
set dotenv-load := true
set dotenv-filename := ".env"

default:
    @just --list

# Start local infrastructure without a GPU.
infra:
    docker compose up -d --wait postgres mediamtx

# Start infrastructure, then watch both Go services on the host.
dev: infra watch

[parallel]
watch: watch-api watch-worker

watch-api:
    air -c .air.api.toml

watch-worker:
    air -c .air.worker.toml

lint:
    golangci-lint run

spell:
    typos

# Build and run both Go entry points with their dependencies.
up:
    docker compose --profile app up -d --build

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

# syntax=docker/dockerfile:1

FROM golang:1.25-alpine3.24 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod \
    go mod download
COPY cmd/ cmd/
COPY internal/ internal/


FROM build AS api-build
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /rise-api ./cmd/api


FROM build AS worker-build
RUN apk add --no-cache build-base pkgconf gstreamer-dev gst-plugins-base-dev
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=1 go build -trimpath -ldflags="-s -w" -o /rise-worker ./cmd/worker

# distroless/static: ~2MB, has ca-certificates + tzdata, runs as nonroot (65532)
FROM gcr.io/distroless/static:nonroot AS api
COPY --from=api-build /rise-api /rise-api
USER 65532:65532
ENTRYPOINT ["/rise-api"]

# NOTE: switch to an nvidia/cuda (glibc) base once the GPU pipeline lands
FROM alpine:3.24 AS worker
# Trim plugins to what the pipeline actually uses (check with gst-inspect-1.0).
# Local checks use gst-inspect-1.0 and gst-launch-1.0.
RUN apk add --no-cache \
    ca-certificates \
    gstreamer-tools \
    gst-plugins-base \
    gst-plugins-good \
    gst-plugins-bad
COPY --from=worker-build /rise-worker /usr/local/bin/rise-worker
# gstreamer writes its plugin registry under $HOME
ENV HOME=/tmp
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/rise-worker"]

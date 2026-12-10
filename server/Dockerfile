# syntax=docker/dockerfile:1
# Build a static relay binary, then ship it on a tiny base image.
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# CGO stays off: the SQLite driver (modernc.org/sqlite) is pure Go.
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/nabd-relay ./cmd/nabd-relay

FROM alpine:3.22
RUN adduser -D -H -u 10001 nabd && apk add --no-cache ca-certificates tzdata && mkdir -p /data && chown nabd /data
USER nabd
WORKDIR /app
COPY --from=build /out/nabd-relay /app/nabd-relay
ENV NABD_ADDR=:8080 \
    NABD_DB=/data/nabd.db
VOLUME ["/data"]
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s \
  CMD wget -qO- http://127.0.0.1:8080/v1/healthz >/dev/null || exit 1
ENTRYPOINT ["/app/nabd-relay"]

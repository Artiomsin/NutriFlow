#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

BRANCH="${DEPLOY_BRANCH:-dev}"
ENV_FILE=".env.production"
COMPOSE_FILE="docker-compose.prod.yml"
BACKUP_DIR="/srv/nutriflow/backups"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: $ENV_FILE not found. Copy .env.production.example to .env.production first." >&2
  exit 1
fi

read_env() {
  local key="$1"
  local default="$2"
  local val
  val="$(grep -E "^${key}=" "$ENV_FILE" | tail -n 1 | cut -d '=' -f 2- | sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//" || true)"
  echo "${val:-$default}"
}

PG_USER="$(read_env POSTGRES_USER nutriflow)"
PG_DB="$(read_env POSTGRES_DB nutriflow)"

compose() {
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"
}

echo "==> 1/6 Pre-deploy PostgreSQL backup"
if compose ps --status running --services | grep -qx "postgres"; then
  mkdir -p "$BACKUP_DIR"
  BACKUP_FILE="$BACKUP_DIR/pre-deploy_$(date +%Y-%m-%d_%H-%M-%S).dump"
  compose exec -T postgres pg_dump -U "$PG_USER" -d "$PG_DB" -Fc > "$BACKUP_FILE"
  echo "    Saved backup: $BACKUP_FILE"
  find "$BACKUP_DIR" -name "pre-deploy_*.dump" -type f -mtime +14 -delete
else
  echo "    Postgres is not running yet, skipping backup."
fi

echo "==> 2/6 Pulling latest code from origin/$BRANCH"
git fetch origin "$BRANCH"
git pull --ff-only origin "$BRANCH"

echo "==> 3/6 Building API image"
compose build api

echo "==> 4/6 Ensuring infrastructure containers are running"
compose up -d postgres valkey minio minio-init

echo "==> 5/6 Running database migrations"
compose run --rm --no-deps api bun run migrate

echo "==> 6/6 Starting updated API container"
compose up -d --no-deps api

echo "==> Waiting for /api/health/ready"
for attempt in $(seq 1 30); do
  if curl --fail --silent http://127.0.0.1:3000/api/health/ready >/dev/null; then
    echo "Deploy succeeded! API is ready."
    exit 0
  fi
  sleep 1
done

echo "ERROR: API failed healthcheck after deploy. Recent logs:" >&2
compose logs --tail=50 api >&2
exit 1

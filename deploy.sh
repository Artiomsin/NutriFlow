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

if [[ "${DEPLOY_REEXEC:-0}" != "1" ]]; then
  echo "==> 1/7 Pulling latest code from origin/$BRANCH"
  BEFORE_HASH="$(sha256sum "$0" | awk '{print $1}')"
  git fetch origin "$BRANCH"
  git pull --ff-only origin "$BRANCH"
  AFTER_HASH="$(sha256sum "$0" | awk '{print $1}')"
  if [[ "$BEFORE_HASH" != "$AFTER_HASH" ]]; then
    echo "    deploy.sh updated, reloading..."
    exec env DEPLOY_REEXEC=1 "$0" "$@"
  fi
fi

echo "==> 2/7 Pre-deploy PostgreSQL backup"
if compose ps --status running --services | grep -qx "postgres"; then
  mkdir -p "$BACKUP_DIR"
  BACKUP_FILE="$BACKUP_DIR/pre-deploy_$(date +%Y-%m-%d_%H-%M-%S).dump"
  compose exec -T postgres pg_dump -U "$PG_USER" -d "$PG_DB" -Fc > "$BACKUP_FILE"
  echo "    Saved backup: $BACKUP_FILE"
  find "$BACKUP_DIR" -name "pre-deploy_*.dump" -type f -mtime +14 -delete
else
  echo "    Postgres is not running yet, skipping backup."
fi

echo "==> 3/7 Building API image"
compose build api

echo "==> 4/7 Ensuring infrastructure containers are running"
compose up -d postgres valkey minio ai-proxy

echo "==> 5/7 Ensuring S3 buckets exist"
compose run --rm --no-deps api bun -e '
  import { CreateBucketCommand, S3Client } from "@aws-sdk/client-s3";
  const endpoint = process.env.AWS_ENDPOINT_URL_S3 || process.env.S3_ENDPOINT;
  const accessKeyId = process.env.AWS_ACCESS_KEY_ID || process.env.S3_ACCESS_KEY_ID;
  const secretAccessKey = process.env.AWS_SECRET_ACCESS_KEY || process.env.S3_SECRET_ACCESS_KEY;
  if (!endpoint || !accessKeyId || !secretAccessKey) process.exit(0);
  for (let i = 0; i < 30; i++) {
    try {
      const res = await fetch(`${endpoint.replace(/\/$/, "")}/minio/health/live`);
      if (res.ok) break;
    } catch {}
    if (i === 29) throw new Error("MinIO did not become ready in time");
    await Bun.sleep(1000);
  }
  const s3 = new S3Client({
    region: process.env.AWS_REGION || "us-east-1",
    endpoint,
    forcePathStyle: true,
    credentials: { accessKeyId, secretAccessKey },
  });
  for (const bucket of [process.env.S3_PUBLIC_BUCKET || "nutriflow-public", process.env.S3_PRIVATE_BUCKET || "nutriflow-private"]) {
    try {
      await s3.send(new CreateBucketCommand({ Bucket: bucket }));
      console.log(`Created bucket: ${bucket}`);
    } catch (err: any) {
      if (err?.name !== "BucketAlreadyOwnedByYou" && err?.name !== "BucketAlreadyExists") throw err;
    }
  }
'

echo "==> 6/7 Running database migrations"
compose run --rm --no-deps api bun run migrate

echo "==> 7/7 Starting updated API container"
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

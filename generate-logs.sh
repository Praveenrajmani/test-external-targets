#!/bin/bash
set -e

MINIO_ENDPOINT="${MINIO_ENDPOINT:-http://localhost:9000}"
MINIO_ROOT_USER="${MINIO_ROOT_USER:-minioadmin}"
MINIO_ROOT_PASSWORD="${MINIO_ROOT_PASSWORD:-minioadmin}"
ALIAS="testminio"
COUNT="${1:-50}"

echo "=== MinIO External Targets - Log Generator ==="
echo "  Endpoint:   $MINIO_ENDPOINT"
echo "  Operations: $COUNT"
echo ""

# --- Check mc ---
if ! command -v mc &>/dev/null; then
    echo "Error: mc (MinIO Client) is not installed."
    echo "Install: https://min.io/docs/minio/linux/reference/minio-mc.html"
    exit 1
fi

# --- Setup alias ---
mc alias set "$ALIAS" "$MINIO_ENDPOINT" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" --api S3v4 > /dev/null 2>&1

# --- API Logs: S3 Operations ---
echo "--- Generating API Logs (S3 operations) ---"

BUCKET="test-logs-$(date +%s)"
mc mb "$ALIAS/$BUCKET" --ignore-existing > /dev/null
echo "  Created bucket: $BUCKET"

# Upload objects
echo "  Uploading $COUNT objects..."
for i in $(seq 1 "$COUNT"); do
    dd if=/dev/urandom bs=1024 count=$((RANDOM % 10 + 1)) 2>/dev/null | mc pipe "$ALIAS/$BUCKET/object-$i" > /dev/null
done

# List objects
echo "  Listing objects..."
mc ls "$ALIAS/$BUCKET" > /dev/null

# Stat objects
STAT_COUNT=$((COUNT < 10 ? COUNT : 10))
echo "  Stat-ing $STAT_COUNT objects..."
for i in $(seq 1 "$STAT_COUNT"); do
    mc stat "$ALIAS/$BUCKET/object-$i" > /dev/null 2>&1 || true
done

# Download objects
DL_COUNT=$((COUNT < 20 ? COUNT : 20))
echo "  Downloading $DL_COUNT objects..."
for i in $(seq 1 "$DL_COUNT"); do
    mc cat "$ALIAS/$BUCKET/object-$i" > /dev/null 2>&1 || true
done

# Delete some objects
DEL_COUNT=$((COUNT < 5 ? COUNT : 5))
echo "  Deleting $DEL_COUNT objects..."
for i in $(seq 1 "$DEL_COUNT"); do
    mc rm "$ALIAS/$BUCKET/object-$i" > /dev/null 2>&1 || true
done

echo ""

# --- Audit Logs: Admin Operations ---
echo "--- Generating Audit Logs (admin operations) ---"

echo "  Creating test user..."
mc admin user add "$ALIAS" testuser testpassword123456 2>/dev/null || true

echo "  Attaching policy..."
mc admin policy attach "$ALIAS" readwrite --user testuser 2>/dev/null || true

echo "  Listing users..."
mc admin user list "$ALIAS" > /dev/null 2>&1 || true

echo "  Getting server info..."
mc admin info "$ALIAS" > /dev/null 2>&1 || true

echo "  Enabling bucket versioning..."
mc version enable "$ALIAS/$BUCKET" 2>/dev/null || true

echo "  Creating service account..."
mc admin user svcacct add "$ALIAS" "$MINIO_ROOT_USER" > /dev/null 2>&1 || true

echo "  Detaching policy..."
mc admin policy detach "$ALIAS" readwrite --user testuser 2>/dev/null || true

echo "  Removing test user..."
mc admin user remove "$ALIAS" testuser 2>/dev/null || true

echo ""
echo "=== Log generation complete ==="
echo ""
echo "Run ./verify.sh to check that logs were received."

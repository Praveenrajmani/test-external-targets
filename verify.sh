#!/bin/bash
set -e

PASS=0
FAIL=0

pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1"; FAIL=$((FAIL + 1)); }

echo "=== MinIO External Targets - Verification ==="
echo ""

# --- Webhook Stats ---
echo "--- Webhook Receiver ---"
STATS=$(curl -sf http://localhost:9090/stats 2>/dev/null) || true
if [ -n "$STATS" ]; then
    API_WH=$(echo "$STATS" | python3 -c "import sys,json; print(json.load(sys.stdin)['api_logs_received'])" 2>/dev/null || echo "0")
    AUDIT_WH=$(echo "$STATS" | python3 -c "import sys,json; print(json.load(sys.stdin)['audit_logs_received'])" 2>/dev/null || echo "0")

    if [ "$API_WH" -gt 0 ] 2>/dev/null; then
        pass "API logs received via webhook: $API_WH"
    else
        fail "No API logs received via webhook"
    fi

    if [ "$AUDIT_WH" -gt 0 ] 2>/dev/null; then
        pass "Audit logs received via webhook: $AUDIT_WH"
    else
        fail "No audit logs received via webhook"
    fi
else
    fail "Cannot reach webhook receiver at http://localhost:9090/stats"
fi

echo ""

# --- Kafka Topics ---
echo "--- Kafka Topics ---"

echo "  Checking api-logs topic..."
API_KAFKA=$(docker exec kafka kafka-console-consumer \
    --bootstrap-server localhost:29092 \
    --topic api-logs \
    --from-beginning \
    --timeout-ms 5000 2>/dev/null | wc -l || echo "0")

if [ "$API_KAFKA" -gt 0 ] 2>/dev/null; then
    pass "API logs in Kafka: $API_KAFKA messages"
else
    fail "No API logs in Kafka api-logs topic"
fi

echo "  Checking audit-logs topic..."
AUDIT_KAFKA=$(docker exec kafka kafka-console-consumer \
    --bootstrap-server localhost:29092 \
    --topic audit-logs \
    --from-beginning \
    --timeout-ms 5000 2>/dev/null | wc -l || echo "0")

if [ "$AUDIT_KAFKA" -gt 0 ] 2>/dev/null; then
    pass "Audit logs in Kafka: $AUDIT_KAFKA messages"
else
    fail "No audit logs in Kafka audit-logs topic"
fi

echo ""

# --- Sample Entries ---
echo "--- Sample Entries ---"
echo ""

echo "Last API log entry (webhook):"
curl -sf "http://localhost:9090/entries?type=api" 2>/dev/null | python3 -c "
import sys, json
entries = json.load(sys.stdin)
if entries:
    print(json.dumps(entries[-1], indent=2)[:500])
else:
    print('  (none)')
" 2>/dev/null || echo "  (unavailable)"

echo ""

echo "Last audit log entry (webhook):"
curl -sf "http://localhost:9090/entries?type=audit" 2>/dev/null | python3 -c "
import sys, json
entries = json.load(sys.stdin)
if entries:
    print(json.dumps(entries[-1], indent=2)[:500])
else:
    print('  (none)')
" 2>/dev/null || echo "  (unavailable)"

echo ""
echo "Last API log entry (Kafka):"
docker exec kafka kafka-console-consumer \
    --bootstrap-server localhost:29092 \
    --topic api-logs \
    --from-beginning \
    --timeout-ms 3000 2>/dev/null | tail -1 | python3 -m json.tool 2>/dev/null | head -20 || echo "  (unavailable)"

echo ""
echo "Last audit log entry (Kafka):"
docker exec kafka kafka-console-consumer \
    --bootstrap-server localhost:29092 \
    --topic audit-logs \
    --from-beginning \
    --timeout-ms 3000 2>/dev/null | tail -1 | python3 -m json.tool 2>/dev/null | head -20 || echo "  (unavailable)"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="

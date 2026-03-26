# MinIO AIStor External Targets Test Setup

Test setup for verifying MinIO AIStor external log targets (Kafka + Webhook) for API and audit logs.

## Architecture

```
                     ┌──────────────────┐
                     │   MinIO AIStor   │
                     │  (single node)   │
                     └────────┬─────────┘
                              │
              ┌───────────────┼───────────────┐
              │               │               │
      API logs (Kafka)  API logs (Webhook)    │
    Audit logs (Kafka)  Audit logs (Webhook)  │
              │               │               │
              ▼               ▼               │
    ┌─────────────┐  ┌────────────────┐       │
    │    Kafka     │  │    Webhook     │       │
    │  (KRaft)    │  │   Receiver     │       │
    │             │  │  (Go HTTP)     │       │
    │ Topics:     │  │                │       │
    │  api-logs   │  │ POST /api-logs │       │
    │  audit-logs │  │ POST /audit-logs│      │
    └─────────────┘  │ GET  /stats    │       │
                     └────────────────┘       │
```

## External Targets Configured

| Log Type   | Kafka Topic  | Webhook Endpoint                   |
| ---------- | ------------ | ---------------------------------- |
| API logs   | `api-logs`   | `http://webhook:9090/api-logs`     |
| Audit logs | `audit-logs` | `http://webhook:9090/audit-logs`   |

## Prerequisites

- Docker and Docker Compose v2
- `mc` (MinIO Client) for log generation
- MinIO AIStor Docker image
- MinIO AIStor license

## Quick Start

```bash
# 1. Configure image and license
cp .env.sample .env
# Edit .env and set MINIO_IMAGE and MINIO_LICENSE

# 2. Start all services
./run.sh

# 3. Generate API and audit logs
./generate-logs.sh

# 4. Verify logs were received
./verify.sh
```

## Services

| Service   | Port(s)    | Description                           |
| --------- | ---------- | ------------------------------------- |
| MinIO     | 9000, 9001 | Object storage server (API + Console) |
| Kafka     | 9092       | Message broker (KRaft mode)           |
| Webhook   | 9090       | HTTP receiver for log entries         |

## Environment Variables

MinIO is configured via these environment variables in `docker-compose.yaml`:

```bash
# API logs -> Kafka
MINIO_LOG_API_KAFKA_ENABLE=on
MINIO_LOG_API_KAFKA_BROKERS=kafka:29092
MINIO_LOG_API_KAFKA_TOPIC=api-logs

# API logs -> Webhook
MINIO_LOG_API_WEBHOOK_ENABLE=on
MINIO_LOG_API_WEBHOOK_ENDPOINT=http://webhook:9090/api-logs

# Audit logs -> Kafka
MINIO_LOG_AUDIT_KAFKA_ENABLE=on
MINIO_LOG_AUDIT_KAFKA_BROKERS=kafka:29092
MINIO_LOG_AUDIT_KAFKA_TOPIC=audit-logs

# Audit logs -> Webhook
MINIO_LOG_AUDIT_WEBHOOK_ENABLE=on
MINIO_LOG_AUDIT_WEBHOOK_ENDPOINT=http://webhook:9090/audit-logs
```

## Verification

### Webhook

```bash
# Check counts
curl -s http://localhost:9090/stats | jq

# View last entries
curl -s "http://localhost:9090/entries?type=api" | jq '.[-1]'
curl -s "http://localhost:9090/entries?type=audit" | jq '.[-1]'
```

### Kafka

```bash
# List topics
docker exec kafka kafka-topics --bootstrap-server localhost:29092 --list

# Consume API logs
docker exec kafka kafka-console-consumer \
    --bootstrap-server localhost:29092 \
    --topic api-logs \
    --from-beginning \
    --timeout-ms 5000

# Consume audit logs
docker exec kafka kafka-console-consumer \
    --bootstrap-server localhost:29092 \
    --topic audit-logs \
    --from-beginning \
    --timeout-ms 5000
```

## Cleanup

```bash
docker compose down -v
```

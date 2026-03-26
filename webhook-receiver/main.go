package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const maxStored = 100

type receiver struct {
	apiCount   atomic.Int64
	auditCount atomic.Int64

	mu         sync.Mutex
	apiLastN   []json.RawMessage
	auditLastN []json.RawMessage
}

func (r *receiver) handleAPILogs(w http.ResponseWriter, req *http.Request) {
	r.handleLogs(w, req, "api", &r.apiCount, &r.apiLastN)
}

func (r *receiver) handleAuditLogs(w http.ResponseWriter, req *http.Request) {
	r.handleLogs(w, req, "audit", &r.auditCount, &r.auditLastN)
}

func (r *receiver) handleLogs(w http.ResponseWriter, req *http.Request, logType string, counter *atomic.Int64, store *[]json.RawMessage) {
	body, err := io.ReadAll(req.Body)
	if err != nil {
		http.Error(w, "failed to read body", http.StatusBadRequest)
		return
	}
	defer req.Body.Close()

	entries := splitEntries(body)
	count := int64(len(entries))
	if count == 0 {
		count = 1
	}
	counter.Add(count)

	for _, entry := range entries {
		log.Printf("[%s] %s", strings.ToUpper(logType), truncate(string(entry), 300))
	}

	r.mu.Lock()
	for _, entry := range entries {
		*store = append(*store, entry)
		if len(*store) > maxStored {
			*store = (*store)[len(*store)-maxStored:]
		}
	}
	r.mu.Unlock()

	w.WriteHeader(http.StatusOK)
}

// splitEntries handles both single JSON objects and newline-delimited
// JSON (batch mode) that MinIO webhook targets may send.
func splitEntries(data []byte) []json.RawMessage {
	data = bytes.TrimSpace(data)
	if len(data) == 0 {
		return nil
	}

	var entries []json.RawMessage
	decoder := json.NewDecoder(bytes.NewReader(data))
	for decoder.More() {
		var raw json.RawMessage
		if err := decoder.Decode(&raw); err != nil {
			return []json.RawMessage{data}
		}
		entries = append(entries, raw)
	}
	if len(entries) == 0 {
		entries = append(entries, data)
	}
	return entries
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n] + "..."
}

func (r *receiver) handleStats(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]any{
		"api_logs_received":   r.apiCount.Load(),
		"audit_logs_received": r.auditCount.Load(),
		"timestamp":           time.Now().UTC().Format(time.RFC3339),
	})
}

func (r *receiver) handleEntries(w http.ResponseWriter, req *http.Request) {
	logType := req.URL.Query().Get("type")
	r.mu.Lock()
	defer r.mu.Unlock()

	var entries []json.RawMessage
	switch logType {
	case "api":
		entries = r.apiLastN
	case "audit":
		entries = r.auditLastN
	default:
		http.Error(w, "specify ?type=api or ?type=audit", http.StatusBadRequest)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(entries)
}

func (r *receiver) handleHealth(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusOK)
	fmt.Fprintln(w, "ok")
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "9090"
	}

	r := &receiver{
		apiLastN:   make([]json.RawMessage, 0),
		auditLastN: make([]json.RawMessage, 0),
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/api-logs", r.handleAPILogs)
	mux.HandleFunc("/audit-logs", r.handleAuditLogs)
	mux.HandleFunc("/stats", r.handleStats)
	mux.HandleFunc("/entries", r.handleEntries)
	mux.HandleFunc("/health", r.handleHealth)

	log.Printf("Webhook receiver listening on :%s", port)
	log.Printf("  POST /api-logs    - receive API log entries")
	log.Printf("  POST /audit-logs  - receive audit log entries")
	log.Printf("  GET  /stats       - received entry counts")
	log.Printf("  GET  /entries     - last %d entries (?type=api|audit)", maxStored)
	log.Printf("  GET  /health      - health check")
	log.Fatal(http.ListenAndServe(":"+port, mux))
}

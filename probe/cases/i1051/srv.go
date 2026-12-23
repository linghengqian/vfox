// srv.go: a tiny HTTP server for the probe of version-fox/vfox#1051 (stdlib only).
//
//	srv -addr 127.0.0.1:8765 -dir DIR -log FILE
//
// GET /content        200, Content-Length: 0 (an empty body)
// GET /status/NNN     the status NNN, with a short text body
// GET /tool           200, a small non-empty body that is not an archive
// anything else       the file of that name below DIR (404 when there is none)
//
// Every answer is appended to the log as "METHOD PATH STATUS BYTES", so the probe can print what the
// server said without needing curl.
package main

import (
	"flag"
	"fmt"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:8765", "listen address")
	dir := flag.String("dir", ".", "directory served for other paths")
	logPath := flag.String("log", "", "file that receives one line per answer")
	flag.Parse()

	var mu sync.Mutex
	logf := func(method, path string, status, n int) {
		if *logPath == "" {
			return
		}
		mu.Lock()
		defer mu.Unlock()
		f, err := os.OpenFile(*logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
		if err != nil {
			return
		}
		fmt.Fprintf(f, "%s %s %d %d\n", method, path, status, n)
		_ = f.Close()
	}

	handler := http.NewServeMux()
	handler.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		path := r.URL.Path
		switch {
		case path == "/content":
			w.Header().Set("Content-Length", "0")
			w.WriteHeader(http.StatusOK)
			logf(r.Method, path, http.StatusOK, 0)
		case strings.HasPrefix(path, "/status/"):
			code, err := strconv.Atoi(strings.TrimPrefix(path, "/status/"))
			if err != nil || code < 200 || code > 599 {
				http.NotFound(w, r)
				logf(r.Method, path, http.StatusNotFound, 0)
				return
			}
			body := fmt.Sprintf("%d %s\n", code, http.StatusText(code))
			w.Header().Set("Content-Type", "text/plain")
			w.WriteHeader(code)
			n, _ := w.Write([]byte(body))
			logf(r.Method, path, code, n)
		case path == "/tool":
			body := "#!/bin/sh\necho tool\n"
			w.Header().Set("Content-Type", "application/octet-stream")
			w.WriteHeader(http.StatusOK)
			n, _ := w.Write([]byte(body))
			logf(r.Method, path, http.StatusOK, n)
		default:
			name := strings.TrimPrefix(path, "/")
			if name == "" || strings.Contains(name, "..") || strings.ContainsAny(name, "/\\") {
				http.NotFound(w, r)
				logf(r.Method, path, http.StatusNotFound, 0)
				return
			}
			data, err := os.ReadFile(*dir + string(os.PathSeparator) + name)
			if err != nil {
				http.NotFound(w, r)
				logf(r.Method, path, http.StatusNotFound, 0)
				return
			}
			w.Header().Set("Content-Type", "application/octet-stream")
			w.WriteHeader(http.StatusOK)
			n, _ := w.Write(data)
			logf(r.Method, path, http.StatusOK, n)
		}
	})

	srv := &http.Server{Addr: *addr, Handler: handler}
	if err := srv.ListenAndServe(); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
}

// srv: a plugin registry that has no manifests. It answers every request with 404 and appends
// "METHOD PATH" of each request to a log file, so a probe can show what vfox asked for.
//
//	srv -portfile FILE -log FILE [-addr 127.0.0.1:0] [-ttl 45s]
//
// It listens on a free port when the address ends in :0 and writes the port to -portfile once it
// is ready. It exits by itself after -ttl, so a probe that forgets to stop it leaves nothing behind.
package main

import (
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"sync"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:0", "listen address")
	portFile := flag.String("portfile", "", "file that receives the port once the server is ready")
	logFile := flag.String("log", "", "file that receives one line per request")
	ttl := flag.Duration("ttl", 45*time.Second, "exit after this long")
	flag.Parse()
	if *portFile == "" || *logFile == "" {
		fmt.Fprintln(os.Stderr, "usage: srv -portfile FILE -log FILE [-addr 127.0.0.1:0] [-ttl 45s]")
		os.Exit(2)
	}

	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	// An empty log means "no request arrived", so create it before the port is announced.
	if err := os.WriteFile(*logFile, nil, 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}

	var mu sync.Mutex
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		if f, err := os.OpenFile(*logFile, os.O_APPEND|os.O_WRONLY, 0o644); err == nil {
			fmt.Fprintf(f, "%s %s\n", r.Method, r.URL.RequestURI())
			_ = f.Close()
		}
		mu.Unlock()
		http.NotFound(w, r)
	})

	tmp := *portFile + ".tmp"
	port := ln.Addr().(*net.TCPAddr).Port
	if err := os.WriteFile(tmp, []byte(fmt.Sprintf("%d\n", port)), 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	if err := os.Rename(tmp, *portFile); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}

	go func() {
		time.Sleep(*ttl)
		os.Exit(0)
	}()
	_ = http.Serve(ln, handler)
}

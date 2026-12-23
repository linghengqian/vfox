// srv: prints, for every request, the method, the path and the Host and X-One headers it received.
// It does what srv.py of the issue does, without needing python.
//
//	srv -addr 127.0.0.1:18082 -log FILE [-ttl 45s]
//
// One line per request is appended to FILE, for example
//
//	GET /echo?via=get | Host: 127.0.0.1:18082 | X-One: 1
//
// A header that is missing is printed as None, like srv.py does. Every request is answered with 200 and an
// empty body. The server exits by itself after -ttl, so a probe that forgets to stop it leaves nothing behind.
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
	addr := flag.String("addr", "127.0.0.1:18082", "listen address")
	logFile := flag.String("log", "", "file that receives one line per request")
	ttl := flag.Duration("ttl", 45*time.Second, "exit after this long")
	flag.Parse()
	if *logFile == "" {
		fmt.Fprintln(os.Stderr, "usage: srv -addr 127.0.0.1:18082 -log FILE [-ttl 45s]")
		os.Exit(2)
	}
	// The log exists before the port accepts a connection, so a probe that waits for the port can read it.
	if err := os.WriteFile(*logFile, nil, 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	var mu sync.Mutex
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		field := func(name string) string {
			if name == "Host" {
				// Go removes Host from r.Header and keeps it in r.Host.
				if r.Host == "" {
					return "None"
				}
				return r.Host
			}
			if v := r.Header.Get(name); v != "" {
				return v
			}
			return "None"
		}
		mu.Lock()
		if f, err := os.OpenFile(*logFile, os.O_APPEND|os.O_WRONLY, 0o644); err == nil {
			fmt.Fprintf(f, "%s %s | Host: %s | X-One: %s\n", r.Method, r.URL.RequestURI(), field("Host"), field("X-One"))
			_ = f.Close()
		}
		mu.Unlock()
		w.Header().Set("Content-Length", "0")
		w.WriteHeader(http.StatusOK)
	})
	srv := &http.Server{Handler: handler}
	go func() {
		time.Sleep(*ttl)
		_ = srv.Close()
	}()
	if err := srv.Serve(ln); err != nil && err != http.ErrServerClosed {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
}

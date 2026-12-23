// srv: a static file server for the probe of version-fox/vfox#1073.
//
//	srv -dir DIR -portfile FILE [-addr 127.0.0.1:0] [-ttl 45s] [-rate BYTES_PER_SECOND]
//
// It serves the files of DIR with their Content-Length. It listens on a free port when the address
// ends in :0 and writes the port to -portfile once it is ready. With -rate it sends at about that many
// bytes a second (0 sends at once). It exits by itself after -ttl, so a probe that forgets to stop it
// leaves nothing behind.
package main

import (
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"time"
)

// slowWriter sends rate bytes a second, in 20 pieces a second.
type slowWriter struct {
	http.ResponseWriter
	rate int
}

func (w slowWriter) Write(p []byte) (int, error) {
	piece := w.rate / 20
	if piece < 1 {
		piece = 1
	}
	written := 0
	for len(p) > 0 {
		n := piece
		if n > len(p) {
			n = len(p)
		}
		m, err := w.ResponseWriter.Write(p[:n])
		written += m
		if err != nil {
			return written, err
		}
		if f, ok := w.ResponseWriter.(http.Flusher); ok {
			f.Flush()
		}
		p = p[n:]
		time.Sleep(50 * time.Millisecond)
	}
	return written, nil
}

func main() {
	addr := flag.String("addr", "127.0.0.1:0", "listen address")
	dir := flag.String("dir", "", "directory to serve")
	portFile := flag.String("portfile", "", "file that receives the port once the server is ready")
	ttl := flag.Duration("ttl", 45*time.Second, "exit after this long")
	rate := flag.Int("rate", 0, "bytes a second to send; 0 sends at once")
	flag.Parse()
	if *dir == "" || *portFile == "" {
		fmt.Fprintln(os.Stderr, "usage: srv -dir DIR -portfile FILE [-addr 127.0.0.1:0] [-ttl 45s] [-rate N]")
		os.Exit(2)
	}

	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	files := http.FileServer(http.Dir(*dir))
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if *rate > 0 {
			w = slowWriter{ResponseWriter: w, rate: *rate}
		}
		files.ServeHTTP(w, r)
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

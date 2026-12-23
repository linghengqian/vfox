// Command srv is the demo server of the probe for version-fox/vfox#1021, and a small stand-in for curl.
//
//	srv -addr 127.0.0.1:18081 -dir DIR -log FILE
//	    Serves DIR. A path that ends in .tar.gz gets the header "Content-Encoding: gzip", except below /plain/
//	    (the control: the same file served without the header). Each request is appended to FILE as
//	    "METHOD PATH client=NAME accept-encoding=VALUE", where NAME is the first word of the User-Agent.
//	srv -get URL -o FILE [-compressed]
//	    Saves the body of URL to FILE the way curl does: as the server sent it, or, with -compressed,
//	    decoded (curl --compressed).
package main

import (
	"bytes"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"path"
	"strings"
	"sync"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:18081", "listen address (server mode)")
	dir := flag.String("dir", ".", "directory to serve (server mode)")
	logPath := flag.String("log", "", "request log file (server mode)")
	get := flag.String("get", "", "URL to fetch (client mode)")
	out := flag.String("o", "", "output file (client mode)")
	compressed := flag.Bool("compressed", false, "ask for gzip and decode it (client mode)")
	flag.Parse()

	if *get != "" {
		os.Exit(fetch(*get, *out, *compressed))
	}
	if err := serve(*addr, *dir, *logPath); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
}

func serve(addr, dir, logPath string) error {
	var mu sync.Mutex
	root := http.Dir(dir)
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		accept := r.Header.Get("Accept-Encoding")
		if accept == "" {
			accept = "(none)"
		}
		client := r.UserAgent()
		if i := strings.IndexAny(client, "/ "); i >= 0 {
			client = client[:i]
		}
		if client == "" {
			client = "(none)"
		}
		if logPath != "" {
			mu.Lock()
			if f, err := os.OpenFile(logPath, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
				fmt.Fprintf(f, "%s %s client=%s accept-encoding=%s\n", r.Method, r.URL.Path, client, accept)
				_ = f.Close()
			}
			mu.Unlock()
		}

		name := path.Clean("/" + r.URL.Path)
		f, err := root.Open(name)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		defer f.Close()
		info, err := f.Stat()
		if err != nil || info.IsDir() {
			http.NotFound(w, r)
			return
		}
		data, err := io.ReadAll(f)
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		if strings.HasSuffix(name, ".tar.gz") {
			w.Header().Set("Content-Type", "application/gzip")
			if !strings.HasPrefix(name, "/plain/") {
				w.Header().Set("Content-Encoding", "gzip")
			}
		}
		http.ServeContent(w, r, name, time.Time{}, bytes.NewReader(data))
	})
	return http.ListenAndServe(addr, handler)
}

func fetch(url, out string, compressed bool) int {
	if out == "" {
		fmt.Fprintln(os.Stderr, "srv: -o FILE is required with -get")
		return 2
	}
	client := &http.Client{Transport: &http.Transport{DisableCompression: !compressed}}
	resp, err := client.Get(url)
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		return 7
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		fmt.Fprintln(os.Stderr, "srv: unexpected status", resp.Status)
		return 22
	}
	f, err := os.Create(out)
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		return 1
	}
	if _, err := io.Copy(f, resp.Body); err != nil {
		_ = f.Close()
		fmt.Fprintln(os.Stderr, "srv:", err)
		return 1
	}
	if err := f.Close(); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		return 1
	}
	return 0
}

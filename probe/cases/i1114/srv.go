// srv: a tiny static file server for probe scripts (stdlib only).
//
//	srv -addr 127.0.0.1:18114 -dir DIR [-zip NAME=FILE]... [-log FILE]
//
// Before it listens, every -zip NAME=FILE writes DIR/NAME, a zip archive with one entry, main.lua, that holds
// FILE (zip(1) is not on every machine that runs a probe). Each request is logged as "METHOD PATH STATUS"
// to -log (no times, so that a transcript is the same on every run).
package main

import (
	"archive/zip"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

type list []string

func (l *list) String() string     { return strings.Join(*l, ",") }
func (l *list) Set(v string) error { *l = append(*l, v); return nil }

type recorder struct {
	http.ResponseWriter
	status int
}

func (r *recorder) WriteHeader(code int) {
	r.status = code
	r.ResponseWriter.WriteHeader(code)
}

func writeZip(dir, spec string) error {
	name, file, ok := strings.Cut(spec, "=")
	if !ok || name == "" || file == "" {
		return fmt.Errorf("bad -zip %q, want NAME=FILE", spec)
	}
	data, err := os.ReadFile(file)
	if err != nil {
		return err
	}
	out, err := os.Create(filepath.Join(dir, name))
	if err != nil {
		return err
	}
	zw := zip.NewWriter(out)
	w, err := zw.Create("main.lua")
	if err != nil {
		_ = out.Close()
		return err
	}
	if _, err := w.Write(data); err != nil {
		_ = out.Close()
		return err
	}
	if err := zw.Close(); err != nil {
		_ = out.Close()
		return err
	}
	return out.Close()
}

func main() {
	addr := flag.String("addr", "127.0.0.1:18114", "listen address")
	dir := flag.String("dir", ".", "directory to serve")
	logPath := flag.String("log", "", "file that gets one line per request")
	var zips list
	flag.Var(&zips, "zip", "NAME=FILE: write DIR/NAME as a zip that holds FILE as main.lua (repeatable)")
	flag.Parse()

	for _, z := range zips {
		if err := writeZip(*dir, z); err != nil {
			log.Fatal(err)
		}
	}

	var logFile *os.File
	if *logPath != "" {
		f, err := os.Create(*logPath)
		if err != nil {
			log.Fatal(err)
		}
		logFile = f
	}
	var mu sync.Mutex
	files := http.FileServer(http.Dir(*dir))
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rec := &recorder{ResponseWriter: w, status: http.StatusOK}
		files.ServeHTTP(rec, r)
		if logFile != nil {
			mu.Lock()
			_, _ = fmt.Fprintf(logFile, "%s %s %d\n", r.Method, r.URL.Path, rec.status)
			_ = logFile.Sync()
			mu.Unlock()
		}
	})
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	log.Fatal(http.Serve(ln, handler))
}

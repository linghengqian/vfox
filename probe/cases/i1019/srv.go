// A tiny static file server for the probe of version-fox/vfox#1019.
//
//	srv -addr 127.0.0.1:18080 -dir DIRECTORY
//
// It serves the files of DIRECTORY and prints nothing.
package main

import (
	"flag"
	"log"
	"net/http"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:18080", "listen address")
	dir := flag.String("dir", ".", "directory to serve")
	flag.Parse()
	log.SetOutput(discard{})
	srv := &http.Server{Addr: *addr, Handler: http.FileServer(http.Dir(*dir))}
	if err := srv.ListenAndServe(); err != nil {
		panic(err)
	}
}

type discard struct{}

func (discard) Write(p []byte) (int, error) { return len(p), nil }

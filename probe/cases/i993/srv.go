// srv is a stand-in for a company HTTP proxy. It answers every request with 404
// and prints one line per request on standard output, so that a probe can tell
// whether a download went through it: a proxy is sent the absolute URL of the
// request ("GET http://host/path"), a plain server only the path.
//
//	srv -addr 127.0.0.1:0 -ttl 120s
//
// It prints "listening HOST:PORT" once it accepts connections and exits by
// itself after -ttl, so that it never lingers.
package main

import (
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:0", "address to listen on")
	ttl := flag.Duration("ttl", 120*time.Second, "exit after this long")
	flag.Parse()

	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Printf("listening %s\n", ln.Addr().String())

	go func() {
		time.Sleep(*ttl)
		os.Exit(0)
	}()
	_ = http.Serve(ln, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Printf("request %s %s\n", r.Method, r.URL.String())
		http.NotFound(w, r)
	}))
}

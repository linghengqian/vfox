// srv is a plugin registry that lists no plugins: every request is answered
// with 404, as the real registry does for a manifest it does not have.
//
//	srv -addr 127.0.0.1:0 -ttl 120s
//
// It prints "listening HOST:PORT" on standard output once it accepts
// connections, and exits by itself after -ttl so that it never lingers.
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
	_ = http.Serve(ln, http.NotFoundHandler())
}

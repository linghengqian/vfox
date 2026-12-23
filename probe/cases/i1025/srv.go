// A server that goes quiet, for the probe of version-fox/vfox#1025. It replaces the stall.py of the issue.
//
//	srv -addr 127.0.0.1:18080 [-mode stall|silent] [-ttl 120s]
//
// stall (the default): reads the request, sends "200 OK", Content-Length: 1000000 and 100 body bytes, then
// keeps the connection open and says nothing more (what stall.py does).
// silent: reads the request and never answers.
// It prints nothing and exits after the ttl, in case the probe that started it is aborted.
package main

import (
	"flag"
	"net"
	"os"
	"strings"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:18080", "listen address")
	mode := flag.String("mode", "stall", "stall: headers and 100 body bytes, then silence; silent: no answer at all")
	ttl := flag.Duration("ttl", 120*time.Second, "exit after this long")
	flag.Parse()
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		panic(err)
	}
	time.AfterFunc(*ttl, func() { os.Exit(0) })
	for {
		c, err := ln.Accept()
		if err != nil {
			panic(err)
		}
		go serve(c, *mode)
	}
}

func serve(c net.Conn, mode string) {
	buf := make([]byte, 65536)
	_, _ = c.Read(buf)
	if mode == "stall" {
		_, _ = c.Write([]byte("HTTP/1.1 200 OK\r\nContent-Length: 1000000\r\n\r\n" + strings.Repeat("x", 100)))
	}
	time.Sleep(time.Hour)
}

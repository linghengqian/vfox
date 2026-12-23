// Helper for the probe of version-fox/vfox#1024 (stdlib only, one file).
//
//	srv serve -addr 127.0.0.1:18091 -dir . [-ttl 5m]
//	    A static file server (the probe's stand-in for `python3 -m http.server`). It stops by itself after -ttl.
//
//	srv rss -o FILE -- COMMAND [ARG...]
//	    Runs COMMAND with the stdio of this process and writes the peak resident set size of COMMAND, in KiB, to
//	    FILE (the probe's stand-in for `/usr/bin/time -f %M`, which the Linux test container and macOS do not have).
//	    Exits with the exit status of COMMAND. Writes -1 where the operating system does not report it (Windows).
package main

import (
	"errors"
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"os/exec"
	"reflect"
	"runtime"
	"strconv"
	"time"
)

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: srv serve|rss ...")
		os.Exit(2)
	}
	switch os.Args[1] {
	case "serve":
		serve(os.Args[2:])
	case "rss":
		rss(os.Args[2:])
	default:
		fmt.Fprintln(os.Stderr, "usage: srv serve|rss ...")
		os.Exit(2)
	}
}

func serve(args []string) {
	fs := flag.NewFlagSet("serve", flag.ExitOnError)
	addr := fs.String("addr", "127.0.0.1:18080", "listen address")
	dir := fs.String("dir", ".", "directory to serve")
	ttl := fs.Duration("ttl", 5*time.Minute, "stop after this long")
	_ = fs.Parse(args)
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	time.AfterFunc(*ttl, func() { os.Exit(0) })
	_ = http.Serve(ln, http.FileServer(http.Dir(*dir)))
}

func rss(args []string) {
	fs := flag.NewFlagSet("rss", flag.ExitOnError)
	out := fs.String("o", "", "file that receives the peak resident set size in KiB")
	_ = fs.Parse(args)
	cmdline := fs.Args()
	if *out == "" || len(cmdline) == 0 {
		fmt.Fprintln(os.Stderr, "usage: srv rss -o FILE -- COMMAND [ARG...]")
		os.Exit(2)
	}
	cmd := exec.Command(cmdline[0], cmdline[1:]...)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
	err := cmd.Run()
	var exitErr *exec.ExitError
	if err != nil && !errors.As(err, &exitErr) {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(127)
	}
	kib := maxRSSKiB(cmd.ProcessState)
	if err := os.WriteFile(*out, []byte(strconv.FormatInt(kib, 10)+"\n"), 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	os.Exit(cmd.ProcessState.ExitCode())
}

// maxRSSKiB reads Rusage.Maxrss through reflection so that this file compiles on every platform: the field
// exists on Linux and macOS (KiB on Linux, bytes on macOS) and not in the Windows syscall package.
func maxRSSKiB(ps *os.ProcessState) int64 {
	v := reflect.ValueOf(ps.SysUsage())
	if v.Kind() == reflect.Ptr {
		v = v.Elem()
	}
	if v.Kind() != reflect.Struct {
		return -1
	}
	f := v.FieldByName("Maxrss")
	if !f.IsValid() {
		return -1
	}
	n := f.Int()
	if runtime.GOOS == "darwin" {
		n /= 1024
	}
	return n
}

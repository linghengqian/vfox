// srv: the helper of the probe for version-fox/vfox#1113 (standard library only).
//
//	srv -addr 127.0.0.1:18113 -dir DIR     serve DIR over HTTP until the process is killed
//	srv -zip OUT.zip -in FILE              write OUT.zip holding FILE as the single entry main.lua
//
// The second form exists because `zip` is not installed everywhere the probe runs. The entry is stored
// (not compressed) with a fixed modification time, so the same input gives the same bytes on every machine.
package main

import (
	"archive/zip"
	"flag"
	"fmt"
	"net/http"
	"os"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:18113", "listen address")
	dir := flag.String("dir", "", "directory to serve")
	out := flag.String("zip", "", "zip file to write")
	in := flag.String("in", "", "file to put into the zip as main.lua")
	flag.Parse()

	switch {
	case *out != "":
		if err := makeZip(*out, *in); err != nil {
			fmt.Fprintln(os.Stderr, "srv:", err)
			os.Exit(1)
		}
	case *dir != "":
		fmt.Fprintln(os.Stderr, "srv: serving", *dir, "on", *addr)
		if err := http.ListenAndServe(*addr, http.FileServer(http.Dir(*dir))); err != nil {
			fmt.Fprintln(os.Stderr, "srv:", err)
			os.Exit(1)
		}
	default:
		fmt.Fprintln(os.Stderr, "usage: srv -addr ADDR -dir DIR | srv -zip OUT.zip -in FILE")
		os.Exit(2)
	}
}

func makeZip(out, in string) error {
	data, err := os.ReadFile(in)
	if err != nil {
		return err
	}
	f, err := os.Create(out)
	if err != nil {
		return err
	}
	zw := zip.NewWriter(f)
	w, err := zw.CreateHeader(&zip.FileHeader{
		Name:     "main.lua",
		Method:   zip.Store,
		Modified: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC),
	})
	if err != nil {
		_ = f.Close()
		return err
	}
	if _, err := w.Write(data); err != nil {
		_ = f.Close()
		return err
	}
	if err := zw.Close(); err != nil {
		_ = f.Close()
		return err
	}
	return f.Close()
}

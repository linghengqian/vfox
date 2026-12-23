// srv serves a directory over HTTP on 127.0.0.1 and lists modification times.
// It is the helper of probe.sh for version-fox/vfox#1063 and uses only the
// standard library.
//
//	srv -addr 127.0.0.1:8080 -dir DIR       serve DIR until it is killed
//	srv -ls DIR [-fresh-after YYYY-MM-DD]   print the modification time of every
//	                                        entry below DIR, in UTC, to the
//	                                        second; a time after the given date
//	                                        is printed as "extraction time"
//	srv -newer A -than B                    say whether file A was modified after
//	                                        file B, to the nanosecond (the -nt of
//	                                        an old bash may compare whole seconds)
package main

import (
	"flag"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:8080", "address to listen on")
	dir := flag.String("dir", ".", "directory to serve")
	ls := flag.String("ls", "", "list the modification times below this directory instead of serving")
	fresh := flag.String("fresh-after", "", "with -ls: a time after this date (YYYY-MM-DD) is printed as \"extraction time\"")
	newer := flag.String("newer", "", "file to compare, with -than")
	than := flag.String("than", "", "file to compare against, with -newer")
	flag.Parse()

	if *newer != "" {
		a, errA := os.Stat(*newer)
		b, errB := os.Stat(*than)
		if errA != nil || errB != nil {
			fmt.Fprintln(os.Stderr, "srv:", errA, errB)
			os.Exit(1)
		}
		if a.ModTime().After(b.ModTime()) {
			fmt.Printf("%s is newer than %s\n", *newer, *than)
		} else {
			fmt.Printf("%s is not newer than %s\n", *newer, *than)
		}
		return
	}
	if *ls != "" {
		if err := list(*ls, *fresh); err != nil {
			fmt.Fprintln(os.Stderr, "srv:", err)
			os.Exit(1)
		}
		return
	}
	server := &http.Server{
		Addr:     *addr,
		Handler:  http.FileServer(http.Dir(*dir)),
		ErrorLog: log.New(io.Discard, "", 0),
	}
	if err := server.ListenAndServe(); err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
}

func list(root, freshAfter string) error {
	var limit time.Time
	if freshAfter != "" {
		var err error
		if limit, err = time.Parse("2006-01-02", freshAfter); err != nil {
			return err
		}
	}
	return filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		if rel == "." {
			return nil
		}
		info, err := entry.Info() // does not follow a symlink
		if err != nil {
			return err
		}
		modTime := info.ModTime().UTC()
		stamp := modTime.Format("2006-01-02 15:04:05")
		if !limit.IsZero() && modTime.After(limit) {
			stamp = "extraction time"
		}
		fmt.Printf("%-19s  %s\n", stamp, filepath.ToSlash(rel))
		return nil
	})
}

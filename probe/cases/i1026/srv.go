// srv.go: a stand-in for github.com and api.github.com for the install.sh probe. Standard library only.
//
//	srv [-portfile FILE] [-tag v1.1.1] [-assets NAME,NAME,...] [-ttl 100s]
//
// It listens on 127.0.0.1 on a free port and writes "127.0.0.1:PORT" to FILE once it is ready. It serves one
// release, like github.com does:
//
//	GET /repos/version-fox/vfox/releases/latest                  the release as JSON, one key per line
//	GET /repos/version-fox/vfox/releases/tags/<tag>              the same for that tag
//	GET /version-fox/vfox/releases/download/<tag>/<asset>        302 to /objects/<asset> when the release has the
//	                                                             asset, else 404 with the 9-byte body "Not Found"
//	GET /objects/<asset>                                         the .tar.gz: <asset minus .tar.gz>/vfox, a script
//
// The assets default to the Linux tar.gz archives of vfox v1.1.1. The server exits by itself after -ttl.
package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"strings"
	"time"
)

const (
	repoAPI   = "/repos/version-fox/vfox/releases/"
	repoFiles = "/version-fox/vfox/releases/download/"
	objects   = "/objects/"
)

func main() {
	portFile := flag.String("portfile", "", "write 127.0.0.1:PORT here when the server is ready")
	tag := flag.String("tag", "v1.1.1", "the tag of the release")
	assets := flag.String("assets",
		"vfox_1.1.1_linux_aarch64.tar.gz,vfox_1.1.1_linux_armv7.tar.gz,vfox_1.1.1_linux_i386.tar.gz,"+
			"vfox_1.1.1_linux_loong64.tar.gz,vfox_1.1.1_linux_x86_64.tar.gz",
		"comma separated names of the assets the release has")
	ttl := flag.Duration("ttl", 100*time.Second, "exit after this long")
	flag.Parse()

	have := map[string]bool{}
	for _, a := range strings.Split(*assets, ",") {
		if a = strings.TrimSpace(a); a != "" {
			have[a] = true
		}
	}

	notFound := func(w http.ResponseWriter) {
		// What github.com answers for a release asset that does not exist: no redirect, 9 bytes.
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		w.Header().Set("Content-Length", "9")
		w.WriteHeader(http.StatusNotFound)
		_, _ = w.Write([]byte("Not Found"))
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		p := r.URL.Path
		switch {
		case p == repoAPI+"latest" || p == repoAPI+"tags/"+*tag:
			body := fmt.Sprintf("{\n  \"tag_name\": %q,\n  \"name\": %q\n}\n", *tag, *tag)
			w.Header().Set("Content-Type", "application/json; charset=utf-8")
			w.Header().Set("Content-Length", fmt.Sprint(len(body)))
			_, _ = w.Write([]byte(body))
		case strings.HasPrefix(p, repoFiles+*tag+"/"):
			name := strings.TrimPrefix(p, repoFiles+*tag+"/")
			if !have[name] {
				notFound(w)
				return
			}
			http.Redirect(w, r, objects+name, http.StatusFound)
		case strings.HasPrefix(p, objects):
			name := strings.TrimPrefix(p, objects)
			if !have[name] {
				notFound(w)
				return
			}
			data, err := archive(name)
			if err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			w.Header().Set("Content-Type", "application/octet-stream")
			w.Header().Set("Content-Length", fmt.Sprint(len(data)))
			_, _ = w.Write(data)
		default:
			notFound(w)
		}
	})

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintln(os.Stderr, "srv:", err)
		os.Exit(1)
	}
	if *portFile != "" {
		tmp := *portFile + ".tmp"
		if err := os.WriteFile(tmp, []byte(ln.Addr().String()+"\n"), 0o644); err != nil {
			fmt.Fprintln(os.Stderr, "srv:", err)
			os.Exit(1)
		}
		if err := os.Rename(tmp, *portFile); err != nil {
			fmt.Fprintln(os.Stderr, "srv:", err)
			os.Exit(1)
		}
	}
	time.AfterFunc(*ttl, func() { os.Exit(0) })
	_ = http.Serve(ln, mux)
}

// archive builds <name minus .tar.gz>/vfox, laid out like the release archives (wrap_in_directory).
// The "binary" is a shell script that says which asset it came from.
func archive(name string) ([]byte, error) {
	dir := strings.TrimSuffix(name, ".tar.gz")
	script := fmt.Sprintf("#!/bin/sh\necho \"vfox from %s\"\n", name)
	var buf bytes.Buffer
	gz := gzip.NewWriter(&buf)
	tw := tar.NewWriter(gz)
	mod := time.Unix(1700000000, 0)
	if err := tw.WriteHeader(&tar.Header{Name: dir + "/", Typeflag: tar.TypeDir, Mode: 0o755, ModTime: mod}); err != nil {
		return nil, err
	}
	if err := tw.WriteHeader(&tar.Header{Name: dir + "/vfox", Typeflag: tar.TypeReg, Mode: 0o755, Size: int64(len(script)), ModTime: mod}); err != nil {
		return nil, err
	}
	if _, err := tw.Write([]byte(script)); err != nil {
		return nil, err
	}
	if err := tw.Close(); err != nil {
		return nil, err
	}
	if err := gz.Close(); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

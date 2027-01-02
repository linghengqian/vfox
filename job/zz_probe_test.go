package util

import (
	"archive/tar"
	"archive/zip"
	"compress/gzip"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

type pe struct {
	name, link string
	hard       bool
}

// probeWrite makes a harmless archive: files hold the text "marker".
func probeWrite(path string, entries []pe) {
	f, err := os.Create(path)
	if err != nil {
		panic(err)
	}
	defer f.Close()
	if strings.HasSuffix(path, ".zip") {
		w := zip.NewWriter(f)
		for _, e := range entries {
			h := &zip.FileHeader{Name: e.name}
			body := "marker"
			if e.link != "" {
				h.SetMode(fs.ModeSymlink | 0777)
				body = e.link
			} else {
				h.SetMode(0644)
			}
			x, _ := w.CreateHeader(h)
			_, _ = x.Write([]byte(body))
		}
		_ = w.Close()
		return
	}
	g := gzip.NewWriter(f)
	w := tar.NewWriter(g)
	for _, e := range entries {
		h := &tar.Header{Name: e.name, Mode: 0644, Typeflag: tar.TypeReg, Size: 6}
		if e.link != "" {
			h.Typeflag, h.Linkname, h.Size = tar.TypeSymlink, e.link, 0
			if e.hard {
				h.Typeflag = tar.TypeLink
			}
		}
		_ = w.WriteHeader(h)
		if e.link == "" {
			_, _ = w.Write([]byte("marker"))
		}
	}
	_ = w.Close()
	_ = g.Close()
}

func probeList(dir string) string {
	var out []string
	_ = filepath.WalkDir(dir, func(p string, d fs.DirEntry, err error) error {
		if err != nil || p == dir {
			return nil
		}
		rel, _ := filepath.Rel(dir, p)
		s := filepath.ToSlash(rel)
		if d.Type()&fs.ModeSymlink != 0 {
			t, _ := os.Readlink(p)
			s += "->" + filepath.ToSlash(t)
		}
		out = append(out, s)
		return nil
	})
	return strings.Join(out, " ")
}

func TestZZProbe(t *testing.T) {
	base, _ := os.MkdirTemp("", "pb")
	base, _ = filepath.EvalSymlinks(base)
	n := 0
	run := func(label, format string, entries []pe, dest string) {
		n++
		a := filepath.Join(base, fmt.Sprintf("a%d.%s", n, format))
		probeWrite(a, entries)
		err := NewDecompressor(a).Decompress(dest)
		msg := "OK"
		if err != nil {
			msg = "ERR " + strings.ReplaceAll(err.Error(), base, "$B")
		}
		fmt.Printf("PROBE %-22s %-6s %s\n", label, format, msg)
		if runtime.GOOS == "linux" && format == "tar.gz" && strings.HasPrefix(label, "t-") {
			g := filepath.Join(base, fmt.Sprintf("gnu%d", n))
			_ = os.MkdirAll(g, 0755)
			out, e := exec.Command("tar", "-xzf", a, "-C", g).CombinedOutput()
			fmt.Printf("PROBE %-22s gnutar %v %s\n", label, e, out)
		}
	}
	fresh := func() string {
		d := filepath.Join(base, fmt.Sprintf("d%d", n))
		_ = os.MkdirAll(d, 0755)
		return d
	}
	targets := map[string]string{
		"t-cjk100-300bytes": strings.Repeat("\u4e2d", 100),
		"t-accent200-400bytes": strings.Repeat("\u00e9", 200),
		"t-emoji100-400bytes": strings.Repeat("\U0001F600", 100),
		"t-ascii256": strings.Repeat("x", 256),
		"t-dir-cjk100": strings.Repeat("\u4e2d", 100) + "/x",
	}
	if runtime.GOOS == "windows" {
		for k, v := range map[string]string{"t-nul": "nul", "t-con": "con", "t-aux": "aux", "t-com1": "com1", "t-conin": "CONIN$", "t-nul-x": "nul/x", "t-file-nul": "file/nul", "t-pipe": "a|b", "t-lt": "a<b", "t-quote": "a\"b", "t-trail": "x. ", "t-stream": "file:x", "t-deep": strings.Repeat(strings.Repeat("y", 200)+"/", 10) + "z", "t-tab": "a\tb"} {
			targets[k] = v
		}
	}
	for label, target := range targets {
		for _, f := range []string{"tar.gz", "zip"} {
			run(label, f, []pe{{name: "root/file"}, {name: "root/l", link: target}}, fresh())
		}
	}
	if runtime.GOOS == "windows" {
		out, _ := exec.Command("powershell", "-NoProfile", "-Command", "(Get-Volume | Where-Object DriveLetter | ForEach-Object { $_.DriveLetter + ' ' + $_.UniqueId }) -join \"`n\"").CombinedOutput()
		drive := strings.TrimSuffix(filepath.VolumeName(base), ":")
		guid := ""
		for _, line := range strings.Split(string(out), "\n") {
			f := strings.Fields(line)
			if len(f) == 2 && strings.EqualFold(f[0], drive) {
				guid = f[1]
			}
		}
		mnt := filepath.Join(base, "mnt")
		_ = os.MkdirAll(mnt, 0755)
		o, err := exec.Command("mountvol", mnt, guid).CombinedOutput()
		rl, rerr := os.Readlink(mnt)
		fmt.Println("PROBE mount", drive, guid != "", err, strings.TrimSpace(string(o)), "readlink:", rl != "", rerr, strings.HasPrefix(rl, `\\?\Volume`))
		defer func() { _ = exec.Command("mountvol", mnt, "/d").Run() }()
		through := filepath.Join(mnt, strings.TrimPrefix(base, filepath.VolumeName(base)))
		for _, f := range []string{"tar.gz", "zip"} {
			for _, c := range []string{"mnt-existing", "mnt-missing"} {
				d := filepath.Join(through, fmt.Sprintf("%s-%d", c, n))
				if c == "mnt-existing" {
					_ = os.MkdirAll(d, 0755)
				}
				run(c+"-rel", f, []pe{{name: "root/file"}, {name: "root/l", link: "file"}}, d)
				run(c+"-abs", f, []pe{{name: "root/file"}, {name: "root/k", link: filepath.Join(d, "file")}}, d)
				run(c+"-out", f, []pe{{name: "root/o", link: "../x"}}, d)
			}
		}
		_, e := os.Stat(through)
		fmt.Println("PROBE through mount stat", e)
	}
}

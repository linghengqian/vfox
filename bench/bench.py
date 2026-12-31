"""Version manager benchmark: vfox, mise, asdf, SDKMAN!, proto, fnm, nvm on Linux, macOS and Windows.

Every tool lives under its own HOME below $BENCH_WORK, is wired into the shell the way its install guide says, and
installs the same Node.js (and, where supported, Temurin JDK) versions. All comparisons are made inside one machine;
iterations are interleaved between tools. Nothing outside $BENCH_WORK is written.

Usage: python -I bench.py <output-dir>
"""

import ctypes
import functools
import hashlib
import http.server
import json
import os
import platform
import random
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import threading
import time
import traceback
import urllib.request
import zipfile
from pathlib import Path

OS = {"Linux": "linux", "Darwin": "macos", "Windows": "windows"}[platform.system()]
WIN = OS == "windows"
EXE = ".exe" if WIN else ""
OUT = Path(sys.argv[1]).resolve()
WORK = Path(os.environ["BENCH_WORK"]).resolve()
BIN = WORK / "bin"
ROUNDS = int(os.environ.get("BENCH_ROUNDS", "5"))

V = dict(vfox="1.1.1", mise="v2026.12.23", asdf="v0.20.3", proto="v0.65.3", fnm="v1.39.0", nvm="v0.42.0")
N24, N26 = "24.24.0", "26.15.1"
TOOLS = ["vfox", "mise", "proto", "fnm"] if WIN else ["vfox", "mise", "asdf", "sdkman", "proto", "fnm", "nvm"]
UNSUPPORTED = {t: "no native Windows support" for t in ("asdf", "sdkman", "nvm")} if WIN else {}
ECOS = {"vfox": ["node", "java"], "mise": ["node", "java"], "asdf": ["node", "java"], "sdkman": ["java"],
        "proto": ["node"], "fnm": ["node"], "nvm": ["node"]}
SDK_NAME = {"node": "nodejs", "java": "java"}
BASH = shutil.which("bash") if not WIN else None  # runner's newest bash (Homebrew bash on macOS)
PWSH = shutil.which("pwsh")

samples: dict = {}
failures: list = []
notes: dict = {"versions": {}, "java": {}, "direct": {}, "steps": {}, "downloads": {}}


def add(metric, eco, tool, variant, value):
    samples.setdefault((metric, eco, tool, variant), []).append(value)


def guard(label, fn, *args):
    """Run one measurement; a failure is recorded and does not stop the others."""
    try:
        fn(*args)
        return True
    except Exception as e:
        failures.append({"step": label, "error": str(e)[-1500:]})
        print(f"!! {label}: {str(e)[-3000:]}", flush=True)
        traceback.print_exc()
        return False


def log(msg):
    print(f"== {msg}", flush=True)


# ---------------------------------------------------------------- environment

def home(tool, root="h"):
    return WORK / root / tool


def env(tool, root="h", token=False, extra=None):
    h = home(tool, root)
    e = {"LANG": "C.UTF-8", "MISE_YES": "1", "TERM": "dumb"}
    if WIN:
        for k in ("SystemRoot", "SystemDrive", "ComSpec", "PATHEXT", "ProgramFiles", "ProgramFiles(x86)", "ProgramData",
                  "windir", "NUMBER_OF_PROCESSORS", "PROCESSOR_ARCHITECTURE", "OS"):
            if k in os.environ:
                e[k] = os.environ[k]
        sr = os.environ["SystemRoot"]
        e["PATH"] = os.pathsep.join([str(BIN), rf"{sr}\System32", sr, str(Path(PWSH).parent)])
        e.update(USERPROFILE=str(h), HOME=str(h), HOMEDRIVE=h.drive, HOMEPATH=str(h)[len(h.drive):],
                 APPDATA=str(h / "AppData/Roaming"), LOCALAPPDATA=str(h / "AppData/Local"),
                 TEMP=str(h / "AppData/Local/Temp"), TMP=str(h / "AppData/Local/Temp"))
        (h / "AppData/Local/Temp").mkdir(parents=True, exist_ok=True)
        (h / "AppData/Roaming").mkdir(parents=True, exist_ok=True)
    else:
        e["PATH"] = f"{BIN}:/usr/bin:/bin:/usr/sbin:/sbin"
        e["HOME"] = str(h)
        e["USER"] = os.environ.get("USER", "runner")
    e["MISE_CACHE_DIR"] = str(h / ".mise-cache")
    e.update(PROTO_HOME=str(h / ".proto"), SDKMAN_DIR=str(h / ".sdkman"), NVM_DIR=str(h / ".nvm"))
    if token and os.environ.get("GITHUB_TOKEN"):
        e["GITHUB_TOKEN"] = os.environ["GITHUB_TOKEN"]
    e.update(extra or {})
    return e


def run(cmd, e, cwd=None, timeout=900, check=True):
    p = subprocess.run(cmd, env=e, cwd=cwd or e["HOME"], capture_output=True, text=True, errors="replace",
                       timeout=timeout, stdin=subprocess.DEVNULL)
    if check and p.returncode != 0:
        raise RuntimeError(f"{cmd} -> {p.returncode}\n{p.stdout[-2000:]}\n{p.stderr[-2000:]}")
    return p


# ---------------------------------------------------------------- shell integration

def rc_text(tool, variant):
    if WIN:
        iex = "| Out-String | Invoke-Expression"
        return {
            ("vfox", "default"): 'Invoke-Expression "$(vfox activate pwsh)"',
            ("mise", "default"): f"(& mise activate pwsh) {iex}",
            ("mise", "chpwdonly"): f"$env:MISE_HOOK_ENV_CHPWD_ONLY='1'; (& mise activate pwsh) {iex}",
            ("mise", "shims"): '$env:PATH = "$env:LOCALAPPDATA\\mise\\shims;$env:PATH"',
            ("proto", "default"): '$env:PROTO_HOME="$env:USERPROFILE\\.proto"; $env:PATH="$env:PROTO_HOME\\shims;$env:PROTO_HOME\\bin;$env:PATH"',
            ("proto", "activate"): f'$env:PROTO_HOME="$env:USERPROFILE\\.proto"; $env:PATH="$env:PROTO_HOME\\shims;$env:PROTO_HOME\\bin;$env:PATH"; (& proto activate pwsh) {iex}',
            ("fnm", "default"): f"(& fnm env --use-on-cd --shell powershell) {iex}",
            ("fnm", "nocd"): f"(& fnm env --shell powershell) {iex}",
            ("none", "default"): "",
        }[(tool, variant)]
    proto = 'export PROTO_HOME="$HOME/.proto" PATH="$HOME/.proto/shims:$HOME/.proto/bin:$PATH"'
    sdk = 'export SDKMAN_DIR="$HOME/.sdkman"; source "$SDKMAN_DIR/bin/sdkman-init.sh"'
    return {
        ("vfox", "default"): 'eval "$(vfox activate bash)"',
        ("mise", "default"): 'eval "$(mise activate bash)"',
        ("mise", "chpwdonly"): 'export MISE_HOOK_ENV_CHPWD_ONLY=1; eval "$(mise activate bash)"',
        ("mise", "shims"): 'export PATH="$HOME/.local/share/mise/shims:$PATH"',
        ("asdf", "default"): 'export PATH="$HOME/.asdf/shims:$PATH"',
        ("sdkman", "default"): sdk, ("sdkman", "nohealthcheck"): sdk, ("sdkman", "autoenv"): sdk,
        ("sdkman", "autoenv-nohc"): sdk,
        ("proto", "default"): proto,
        ("proto", "activate"): proto + '; eval "$(proto activate bash)"',
        ("fnm", "default"): 'eval "$(fnm env --use-on-cd --shell bash)"',
        ("fnm", "nocd"): 'eval "$(fnm env --shell bash)"',
        ("nvm", "default"): 'export NVM_DIR="$HOME/.nvm"; . "$NVM_DIR/nvm.sh"',
        ("nvm", "nouse"): 'export NVM_DIR="$HOME/.nvm"; . "$NVM_DIR/nvm.sh" --no-use',
        ("none", "default"): "true",
    }[(tool, variant)]


def rc_file(tool, variant, root="h"):
    h = home(tool, root)
    h.mkdir(parents=True, exist_ok=True)
    f = h / f"rc.{variant}{'.ps1' if WIN else ''}"
    f.write_text(rc_text(tool, variant) + "\n", encoding="utf-8")
    if tool == "sdkman":
        hc = "false" if variant in ("nohealthcheck", "autoenv-nohc") else "true"
        ae = "true" if variant.startswith("autoenv") else "false"
        cfg = h / ".sdkman/etc/config"
        if cfg.exists():
            t = cfg.read_text()
            for k, v in (("sdkman_healthcheck_enable", hc), ("sdkman_selfupdate_feature", hc), ("sdkman_auto_env", ae),
                         ("sdkman_auto_answer", "true")):
                t = re.sub(rf"{k}=.*", f"{k}={v}", t)
            cfg.write_text(t)
    return f


BASH_PRELUDE = r'''
_prompt() {
  local c
  if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]]; then
    for c in "${PROMPT_COMMAND[@]}"; do eval "$c"; done
  else
    eval "${PROMPT_COMMAND:-:}"
  fi
}
timed() { # count tag -- command
  local n=$1 tag=$2 i s e
  for ((i = 0; i < n; i++)); do
    s=$EPOCHREALTIME; eval "$3" >/dev/null 2>&1; e=$EPOCHREALTIME
    echo "@T $tag $s $e"
  done
}
check() { # command expected label
  local o
  eval "$1" >/dev/null 2>&1; hash -r
  o=$( { eval "$2"; } 2>&1 )
  [[ $o == *"$3"* ]] || echo "@E after '$1': wanted $3, got $o"
}
'''

PWSH_PRELUDE = r'''
$ProgressPreference = 'SilentlyContinue'
function _prompt { $null = prompt }
function timed([int]$n, [string]$tag, [string]$cmd) {
  $sb = [scriptblock]::Create($cmd)
  for ($i = 0; $i -lt $n; $i++) {
    $w = [Diagnostics.Stopwatch]::StartNew(); $null = . $sb 2>&1; $w.Stop()
    [Console]::Out.WriteLine("@T $tag 0 $($w.Elapsed.TotalSeconds.ToString([Globalization.CultureInfo]::InvariantCulture))")
  }
}
function check([string]$cmd, [string]$probe, [string]$want) {
  $null = . ([scriptblock]::Create($cmd)) 2>&1
  $o = (. ([scriptblock]::Create($probe)) 2>&1 | Out-String)
  if (-not $o.Contains($want)) { [Console]::Out.WriteLine("@E after '$cmd': wanted $want, got $o") }
}
'''


def in_shell(tool, variant, body, cwd, root="h", token=False, ignore_timing=False):
    """Run `body` inside an interactive-like shell that has the tool wired in. Returns [(tag, ms)]."""
    rc = rc_file(tool, variant, root)
    e = env(tool, root, token)
    if WIN:
        script = home(tool, root) / "body.ps1"
        script.write_text(f"{PWSH_PRELUDE}\n. '{rc}'\n_prompt\n{body}\n", encoding="utf-8")
        cmd = [PWSH, "-NoProfile", "-NoLogo", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(script)]
    else:
        script = home(tool, root) / "body.sh"
        script.write_text(f"{BASH_PRELUDE}\n_prompt >/dev/null 2>&1\n{body}\n")
        cmd = [BASH, "--noprofile", "--rcfile", str(rc), "-i", "-c", f'. "{script}"; exit 0']
    p = run(cmd, e, cwd, check=WIN is False)
    errors = [line for line in p.stdout.splitlines() if line.startswith("@E")]
    if errors or (WIN and p.returncode != 0):
        raise RuntimeError("\n".join(errors[:5]) + p.stdout[-1500:] + p.stderr[-2000:])
    out = []
    for line in p.stdout.splitlines():
        if line.startswith("@T "):
            _, tag, s, end = line.split()
            out.append((tag, (float(end) - float(s)) * 1000))
    return out


# ---------------------------------------------------------------- download and setup

def fetch(url, dest):
    for attempt in range(5):
        try:
            headers = {"User-Agent": "vm-bench"}
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=120) as r, open(dest, "wb") as f:
                shutil.copyfileobj(r, f)
            return
        except Exception:
            if attempt == 4:
                raise
            time.sleep(5)


def download_tools():
    BIN.mkdir(parents=True, exist_ok=True)
    gh = "https://github.com"
    pick = lambda lin, mac, win: {"linux": lin, "macos": mac, "windows": win}[OS]
    assets = {
        "vfox": (f"{gh}/version-fox/vfox/releases/download/v{V['vfox']}/vfox_{V['vfox']}_" + pick("linux_x86_64.tar.gz", "macos_aarch64.tar.gz", "windows_x86_64.zip"), ["vfox"]),
        "mise": (f"{gh}/jdx/mise/releases/download/{V['mise']}/mise-{V['mise']}-" + pick("linux-x64.tar.gz", "macos-arm64.tar.gz", "windows-x64.zip"), ["mise", "mise-shim"]),
        "proto": (f"{gh}/moonrepo/proto/releases/download/{V['proto']}/proto_cli-" + pick("x86_64-unknown-linux-gnu.tar.xz", "aarch64-apple-darwin.tar.xz", "x86_64-pc-windows-msvc.zip"), ["proto", "proto-shim"]),
        "fnm": (f"{gh}/Schniz/fnm/releases/download/{V['fnm']}/fnm-" + pick("linux.zip", "macos.zip", "windows.zip"), ["fnm"]),
    }
    if not WIN:
        assets["asdf"] = (f"{gh}/asdf-vm/asdf/releases/download/{V['asdf']}/asdf-{V['asdf']}-" + pick("linux-amd64.tar.gz", "darwin-arm64.tar.gz", ""), ["asdf"])
    for tool, (url, names) in assets.items():
        d = WORK / "dl" / tool
        d.mkdir(parents=True, exist_ok=True)
        archive = WORK / "dl" / url.rsplit("/", 1)[1]
        fetch(url, archive)
        if archive.suffix == ".zip":
            zipfile.ZipFile(archive).extractall(d)
        else:
            tarfile.open(archive).extractall(d, filter="data")
        for name in names:
            found = [p for p in d.rglob(name + EXE) if p.is_file()]
            if found:
                shutil.copy2(found[0], BIN / (name + EXE))
                os.chmod(BIN / (name + EXE), 0o755)
            elif name == tool:
                raise RuntimeError(f"{name} not found in {url}")


def java_versions():
    plat = {"linux": "linuxx64", "macos": "darwinarm64", "windows": "windowsx64"}[OS]
    fetch(f"https://api.sdkman.io/2/candidates/java/{plat}/versions/all", WORK / "java.txt")
    ids = (WORK / "java.txt").read_text().split(",")
    out = {}
    for major in (17, 21):
        c = [i for i in ids if re.fullmatch(rf"{major}\.[0-9.+]+-tem", i)]
        out[major] = max(c, key=lambda s: [int(x) for x in re.findall(r"\d+", s)])
    notes["java"]["sdkmanIds"] = out
    return out


def ver(tool, eco, side):
    if eco == "node":
        return N24 if side == "a" else N26
    major = 17 if side == "a" else 21
    if tool in ("vfox", "sdkman"):
        return JAVA[major]
    if tool == "mise":
        return f"temurin-{major}"
    return notes["java"]["asdf"][major]


def sh(tool, body, cwd=None, root="h", variant="default"):
    """Setup commands: run in the activated shell with a token for rate limits, output kept for diagnosis."""
    rc = rc_file(tool, variant, root)
    e = env(tool, root, token=True)
    if WIN:
        script = home(tool, root) / "setup.ps1"
        script.write_text(f". '{rc}'\n$ErrorActionPreference='Continue'\n{body}\nexit $LASTEXITCODE\n", encoding="utf-8")
        return run([PWSH, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)], e, cwd)
    script = home(tool, root) / "setup.sh"
    script.write_text(body + "\n")
    return run([BASH, "--noprofile", "--rcfile", str(rc), "-i", "-c", f'. "{script}"'], e, cwd)


def retry(fn, *args, **kw):
    for attempt in range(4):
        try:
            return fn(*args, **kw)
        except Exception:
            if attempt == 3:
                raise
            time.sleep(10)


def install_versions(tool):
    h = home(tool)
    h.mkdir(parents=True, exist_ok=True)
    if tool == "vfox":
        for eco in ECOS[tool]:
            retry(sh, tool, f"vfox add {SDK_NAME[eco]}")
            for side in "ab":
                retry(sh, tool, f"vfox install {SDK_NAME[eco]}@{ver(tool, eco, side)}")
            sh(tool, f"vfox use -g {SDK_NAME[eco]}@{ver(tool, eco, 'b')}")
    elif tool == "mise":
        for eco in ECOS[tool]:
            retry(sh, tool, f"mise use -g {eco}@{ver(tool, eco, 'b')}")
            retry(sh, tool, f"mise install {eco}@{ver(tool, eco, 'a')}")
    elif tool == "asdf":
        retry(sh, tool, "asdf plugin add java https://github.com/halcyon/asdf-java.git")
        retry(sh, tool, "asdf plugin add nodejs https://github.com/asdf-vm/asdf-nodejs.git")
        listing = retry(sh, tool, "asdf list all java").stdout.split()
        notes["java"]["asdf"] = {}
        for major in (17, 21):
            want = re.match(rf"{major}\.\d+\.\d+", JAVA[major]).group(0)
            notes["java"]["asdf"][major] = [v for v in listing if v.startswith(f"temurin-{want}")][-1]
        for eco in ECOS[tool]:
            for side in "ab":
                retry(sh, tool, f"asdf install {SDK_NAME[eco]} {ver(tool, eco, side)}")
            sh(tool, f"asdf set -u {SDK_NAME[eco]} {ver(tool, eco, 'b')}")
    elif tool == "sdkman":
        e = env(tool)
        shutil.rmtree(h / ".sdkman", ignore_errors=True)
        retry(run, [BASH, "-c", f'set -o pipefail; curl -fsSL "https://get.sdkman.io?rcupdate=false" | "{BASH}"'], e)
        rc_file(tool, "default")
        for side in "ab":
            retry(sh, tool, f"sdk install java {ver(tool, 'java', side)}")
        sh(tool, f"sdk default java {ver(tool, 'java', 'b')}")
    elif tool == "proto":
        for side in "ab":
            retry(sh, tool, f"proto install node {ver(tool, 'node', side)}")
        sh(tool, f"proto pin node {N26} --to user")
    elif tool == "fnm":
        for v in (N24, N26):
            retry(sh, tool, f"fnm install {v}")
        sh(tool, f"fnm default {N26}")
    elif tool == "nvm":
        run(["git", "clone", "-q", "--depth", "1", "--branch", V["nvm"], "https://github.com/nvm-sh/nvm.git", str(h / ".nvm")], env(tool))
        for v in (N24, N26):
            retry(sh, tool, f"nvm install {v}")
        sh(tool, f"nvm alias default {N26}")


def make_projects(tool):
    for eco in ("node", "java"):
        for side in "ab":
            d = home(tool) / "p" / f"{eco}-{side}"
            d.mkdir(parents=True, exist_ok=True)
            if tool == "none" or eco not in ECOS[tool]:
                continue
            v = ver(tool, eco, side)
            if tool == "vfox":
                sh(tool, f"vfox use -p {SDK_NAME[eco]}@{v}", d)
            elif tool == "mise":
                sh(tool, f"mise use {eco}@{v}", d)
            elif tool == "asdf":
                sh(tool, f"asdf set {SDK_NAME[eco]} {v}", d)
            elif tool == "proto":
                sh(tool, f"proto pin node {v}", d)
            elif tool == "fnm":
                (d / ".node-version").write_text(v + "\n")
            elif tool == "nvm":
                (d / ".nvmrc").write_text(v + "\n")
            elif tool == "sdkman":
                (d / ".sdkmanrc").write_text(f"java={v}\n")


# ---------------------------------------------------------------- measurements

def probe(eco):
    return ("node --version", f"v{N24}", f"v{N26}") if eco == "node" else ("java -version", '"17.', '"21.')


def switch_cmd(tool, eco, v, variant):
    p = "; _prompt"
    return {
        "vfox": f"vfox use -s {SDK_NAME[eco]}@{v}{p}",
        "mise": f"mise shell {eco}@{v}{p}",
        "asdf": f"asdf set {SDK_NAME[eco]} {v}",
        "sdkman": f"sdk use java {v}",
        "proto": f"proto pin node {v}" + (p if variant == "activate" else ""),
        "fnm": f"fnm use {v}",
        "nvm": f"nvm use {v}",
    }[tool]


def q(s):
    return "'" + s.replace("'", "''" if WIN else "'\\''") + "'"


def m_switch(tool, variant, eco):
    pr, wa, wb = probe(eco)
    a, b = (switch_cmd(tool, eco, ver(tool, eco, s), variant) for s in "ab")
    checks = f"check {q(a)} {q(pr)} {q(wa)}\ncheck {q(b)} {q(pr)} {q(wb)}\n"
    body = checks + f"timed 1 warm {q(a)}\ntimed 1 warm {q(b)}\n" + f"timed 1 s {q(a)}\ntimed 1 s {q(b)}\n" * 10 + checks
    cwd = home(tool) / "p"
    for stale in (".vfox", ".vfox.toml", "mise.toml", ".tool-versions", ".prototools"):
        s = cwd / stale
        shutil.rmtree(s, ignore_errors=True) if s.is_dir() else s.unlink(missing_ok=True)
    for tag, ms in in_shell(tool, variant, body, cwd):
        if tag == "s":
            add("switch", eco, tool, variant, ms)


def m_hook(tool, variant, eco):
    pr, wa, wb = probe(eco)
    verify = not (tool in ("none", "nvm") or (tool == "fnm" and variant != "default") or (tool == "sdkman" and not variant.startswith("autoenv")))
    body = f"cd ../{eco}-b; _prompt\ncd ../{eco}-a; _prompt\n"
    if verify:
        body += f"check 'cd ../{eco}-a; _prompt' {q(pr)} {q(wa)}\ncheck 'cd ../{eco}-b; _prompt' {q(pr)} {q(wb)}\ncheck 'cd ../{eco}-a; _prompt' {q(pr)} {q(wa)}\n"
    body += "timed 20 same '_prompt'\n" + f"timed 1 cd 'cd ../{eco}-b; _prompt'\ntimed 1 cd 'cd ../{eco}-a; _prompt'\n" * 10
    for tag, ms in in_shell(tool, variant, body, home(tool) / "p" / f"{eco}-a"):
        add(f"prompt_{tag}", eco, tool, variant, ms)


def m_query(tool, variant, eco):
    n = SDK_NAME[eco]
    listing, current = {
        "vfox": (f"vfox list {n}", f"vfox current {n}"), "mise": (f"mise ls {eco}", f"mise current {eco}"),
        "asdf": (f"asdf list {n}", f"asdf current {n}"), "sdkman": (None, "sdk current java"),
        "proto": ("proto versions node --installed", None), "fnm": ("fnm list", "fnm current"),
        "nvm": ("nvm ls --no-alias", "nvm current"),
    }[tool]
    body = ""
    if current:
        body += f"timed 10 current {q(current)}\n"
    if listing:
        body += f"timed 10 list {q(listing)}\n"
    for tag, ms in in_shell(tool, variant, body, home(tool) / "p" / f"{eco}-b"):
        add(tag, eco, tool, variant, ms)


def timed_process(cmd, e, cwd, want=None):
    t = time.perf_counter()
    p = subprocess.run(cmd, env=e, cwd=cwd, capture_output=True, stdin=subprocess.DEVNULL, timeout=600)
    ms = (time.perf_counter() - t) * 1000
    text = (p.stdout + p.stderr).decode(errors="replace")
    if want is not None and (p.returncode != 0 or want not in text):
        raise RuntimeError(f"{cmd} -> {p.returncode} {text[-1500:]}")
    return ms


STARTERS = [("none", "default"), ("vfox", "default"), ("mise", "default"), ("mise", "chpwdonly"), ("mise", "shims"),
            ("asdf", "default"), ("sdkman", "default"), ("proto", "default"), ("proto", "activate"), ("fnm", "default"),
            ("fnm", "nocd"), ("nvm", "default"), ("nvm", "nouse")]


def m_startup():
    jobs = []
    for tool, variant in STARTERS:
        if tool != "none" and tool not in READY:
            continue
        rc = rc_file(tool, variant)
        cwd = home(tool) / "p" / ("java-b" if tool == "sdkman" else "node-b")
        for stage in ("rc", "prompt"):
            if WIN:
                script = home(tool) / f"start-{variant}-{stage}.ps1"
                script.write_text(f". '{rc}'\n" + ("$null = prompt\n" if stage == "prompt" else "") + "exit 0\n", encoding="utf-8")
                cmd = [PWSH, "-NoProfile", "-NoLogo", "-ExecutionPolicy", "Bypass", "-File", str(script)]
            else:
                script = home(tool) / f"start-{stage}.sh"
                script.write_text(BASH_PRELUDE + "\n_prompt\n" if stage == "prompt" else "true\n")
                cmd = [BASH, "--noprofile", "--rcfile", str(rc), "-i", "-c", f'. "{script}"; exit 0']
            jobs.append((tool, variant, stage, cmd, env(tool), cwd))
    for i in range(55):
        random.shuffle(jobs)
        for tool, variant, stage, cmd, e, cwd in jobs:
            ms = timed_process(cmd, e, cwd, want="")
            if i >= 5:
                add(f"startup_{stage}", "-", tool, variant, ms)


def find_one(root, *parts):
    hits = sorted(p for p in Path(root).glob("/".join(parts)) if p.exists())
    if not hits:
        raise RuntimeError(f"nothing matches {root}/{'/'.join(parts)}")
    return str(hits[0].resolve())


def direct_binary(tool, eco):
    h = home(tool)
    name = eco + EXE
    if tool == "vfox":
        pattern = f".vfox/cache/{SDK_NAME[eco]}/*{ver(tool, eco, 'b')}/**/bin/{name}" if not (WIN and eco == "node") else f".vfox/cache/nodejs/*{N26}/**/{name}"
    elif tool == "mise":
        base = "AppData/Local/mise" if WIN else ".local/share/mise"
        d = N26 if eco == "node" else "temurin-21*"
        pattern = f"{base}/installs/{eco}/{d}/**/{name}" if WIN and eco == "node" else f"{base}/installs/{eco}/{d}/**/bin/{name}"
    elif tool == "asdf":
        pattern = f".asdf/installs/{SDK_NAME[eco]}/{ver(tool, eco, 'b')}/**/bin/{name}"
    elif tool == "sdkman":
        pattern = f".sdkman/candidates/java/{JAVA[21]}/**/bin/{name}"
    elif tool == "proto":
        pattern = f".proto/tools/node/{N26}/{name}" if WIN else f".proto/tools/node/{N26}/bin/{name}"
    elif tool == "fnm":
        pattern = f"**/node-versions/v{N26}/installation/{name}" if WIN else f"**/node-versions/v{N26}/installation/bin/{name}"
    else:
        pattern = f".nvm/versions/node/v{N26}/bin/node"
    return find_one(h, pattern)


def m_exec(tool, eco):
    h = home(tool)
    e = env(tool)
    flag = "--version" if eco == "node" else "-version"
    want = f"v{N26}" if eco == "node" else '"21.'
    real = direct_binary(tool, eco)
    notes["direct"][f"{tool}/{eco}"] = real.replace(str(WORK), "$WORK")
    exe = lambda n: str(BIN / (n + EXE))
    ways = {"direct": [real, flag]}

    def shim(d):
        hits = [p for p in (d / (eco + x) for x in ((".exe", ".cmd") if WIN else ("",))) if p.exists()]
        return [str(hits[0] if hits else d / (eco + EXE)), flag]

    if tool == "vfox":
        ways["exec"] = [exe("vfox"), "exec", f"{SDK_NAME[eco]}@{ver(tool, eco, 'b')}", "--", eco, flag]
    elif tool == "mise":
        ways["shim"] = shim(h / ("AppData/Local/mise/shims" if WIN else ".local/share/mise/shims"))
        ways["exec"] = [exe("mise"), "exec", "--", eco, flag]
    elif tool == "asdf":
        ways["shim"] = shim(h / ".asdf/shims")
        ways["exec"] = [exe("asdf"), "exec", eco, flag]
    elif tool == "proto":
        ways["shim"] = shim(h / ".proto/shims")
        ways["bin"] = shim(h / ".proto/bin")
        ways["exec"] = [exe("proto"), "run", "node", N26, "--", flag]
    elif tool == "fnm":
        ways["exec"] = [exe("fnm"), "exec", f"--using={N26}", "node", flag]
    elif tool == "nvm":
        ways["exec"] = [BASH, "-c", f'. "{h}/.nvm/nvm.sh" --no-use; nvm exec --silent {N26} node --version']
    ok = []
    for way, cmd in ways.items():
        if guard(f"exec {tool} {eco} {way}", timed_process, cmd, e, str(h), want):
            ok.append((way, cmd))
    for i in range(65):
        random.shuffle(ok)
        for way, cmd in ok:
            ms = timed_process(cmd, e, str(h))
            if i >= 5:
                add(f"exec_{way}", eco, tool, "default", ms)


def peak_rss(cmd, e, cwd):
    """Peak resident memory in bytes of the largest single process (not the sum of the tree)."""
    if WIN:
        class Counters(ctypes.Structure):
            _fields_ = [("cb", ctypes.c_ulong), ("faults", ctypes.c_ulong)] + [(n, ctypes.c_size_t) for n in
                        ("peak", "ws", "qpp", "qp", "qnpp", "qnp", "pf", "ppf")]
        p = subprocess.Popen(cmd, env=e, cwd=cwd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
        p.wait(timeout=600)
        c = Counters()
        c.cb = ctypes.sizeof(c)
        fn = ctypes.WinDLL("psapi").GetProcessMemoryInfo
        fn.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong]
        if p.returncode != 0 or not fn(int(p._handle), ctypes.byref(c), c.cb):
            raise RuntimeError(f"{cmd} -> {p.returncode}")
        return c.peak
    flag = ["-l"] if OS == "macos" else ["-f", "%M"]
    p = subprocess.run(["/usr/bin/time", *flag, *cmd], env=e, cwd=cwd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=600)
    if p.returncode != 0:
        raise RuntimeError(f"{cmd} -> {p.returncode} {p.stderr[-800:]}")
    if OS == "macos":
        return int(re.search(r"(\d+)\s+maximum resident set size", p.stderr).group(1))
    return int(p.stderr.strip().splitlines()[-1]) * 1024


def m_memory(tool, eco):
    h = home(tool)
    e = env(tool, extra={"__VFOX_SHELL": "pwsh" if WIN else "bash", "__VFOX_PID": str(os.getpid()),
                         "__VFOX_CURTMPPATH": str(h / ".vfox/tmp/mem")})
    cwd = str(h / "p" / f"{eco}-b")
    n = SDK_NAME[eco]
    x = lambda t, *a: [str(BIN / (t + EXE)), *a]
    nv = f'. "{h}/.nvm/nvm.sh" --no-use; '
    sdk = f'. "{h}/.sdkman/bin/sdkman-init.sh"; '
    sh_ = "pwsh" if WIN else "bash"
    ops = {
        "vfox": [("mem_current", x("vfox", "current", n)), ("mem_list", x("vfox", "list", n)), ("mem_hook", x("vfox", "env", "-s", sh_))],
        "mise": [("mem_current", x("mise", "current", eco)), ("mem_list", x("mise", "ls", eco)), ("mem_hook", x("mise", "hook-env", "-s", sh_))],
        "asdf": [("mem_current", x("asdf", "current", n)), ("mem_list", x("asdf", "list", n))],
        "sdkman": [("mem_current", [BASH, "-c", sdk + "sdk current java"])],
        "proto": [("mem_list", x("proto", "versions", "node", "--installed")), ("mem_hook", x("proto", "activate", sh_, "--export"))],
        "fnm": [("mem_list", x("fnm", "list"))],
        "nvm": [("mem_current", [BASH, "-c", nv + "nvm current"]), ("mem_list", [BASH, "-c", nv + "nvm ls --no-alias"])],
    }[tool]
    for metric, cmd in ops:
        def one():
            for _ in range(10):
                add(metric, eco, tool, "activate" if (tool, metric) == ("proto", "mem_hook") else "default", peak_rss(cmd, e, cwd))
        guard(f"{metric} {tool} {eco}", one)


def tree_size(path, exclude=()):
    path = Path(path)
    if path.is_file():
        return path.stat().st_size
    total = 0
    for root, dirs, files in os.walk(path):
        dirs[:] = [d for d in dirs if d not in exclude]
        total += sum((Path(root) / f).stat().st_size for f in files if not (Path(root) / f).is_symlink())
    return total


def m_size():
    b = lambda *n: sum((BIN / (x + EXE)).stat().st_size for x in n if (BIN / (x + EXE)).exists())
    for tool in READY:
        def one():
            if tool == "nvm":
                size = tree_size(home(tool) / ".nvm", (".git", ".cache", "versions", "test", "alias"))
            elif tool == "sdkman":
                size = tree_size(home(tool) / ".sdkman", ("candidates", "tmp", "var"))
            else:
                size = b(tool, f"{tool}-shim")
            add("size_program", "-", tool, "default", size)
            plugin = {"vfox": ".vfox/plugin/nodejs", "asdf": ".asdf/plugins/nodejs"}.get(tool)
            if plugin:
                add("size_node_plugin", "-", tool, "default", tree_size(home(tool) / plugin))
            if tool == "proto":
                add("size_node_plugin", "-", tool, "default", sum(p.stat().st_size for p in (home(tool) / ".proto/plugins").glob("node-*.wasm")))
        guard(f"size {tool}", one)


def m_remote():
    cmds = {"vfox": "vfox search nodejs", "mise": "mise ls-remote node", "asdf": "asdf list all nodejs",
            "proto": "proto versions node", "fnm": "fnm ls-remote", "nvm": "nvm ls-remote"}
    notes["remoteCounts"] = {}
    for _ in range(5):
        tools = [t for t in cmds if t in READY]
        random.shuffle(tools)
        for t in tools:
            def one():
                h = home(t)
                for p in {"vfox": [".vfox/plugin/nodejs/.available.cache", ".vfox/plugin/nodejs/.lts-cache"],
                          "mise": [".mise-cache"],
                          "proto": [".proto/temp"]}.get(t, []):
                    f = h / p
                    shutil.rmtree(f, ignore_errors=True) if f.is_dir() else f.unlink(missing_ok=True)
                if t == "nvm":
                    shutil.rmtree(h / ".nvm/.cache", ignore_errors=True)
                body = f"{cmds[t]} 2>&1 | grep -cE '[0-9]+\\.[0-9]+\\.[0-9]+' >&1"
                if WIN:
                    body = f"(@({cmds[t]} 2>&1) | Select-String '\\d+\\.\\d+\\.\\d+').Count"
                for state in ("cold", "warm"):
                    e = env(t)
                    if WIN:
                        cmd = [PWSH, "-NoProfile", "-Command", body]
                    else:
                        pre = f'. "{h}/.nvm/nvm.sh" --no-use; ' if t == "nvm" else ""
                        cmd = [BASH, "--noprofile", "--norc", "-c", pre + body]
                    start = time.perf_counter()
                    p = run(cmd, e, check=False)
                    ms = (time.perf_counter() - start) * 1000
                    count = int((p.stdout.split() or ["0"])[-1])
                    if count < 100:
                        raise RuntimeError(f"{t} listed only {count}: {p.stdout[-300:]} {p.stderr[-800:]}")
                    notes["remoteCounts"][t] = count
                    add("remote", "node", t, state, ms)
            guard(f"remote {t}", one)


# ---------------------------------------------------------------- fresh install through a local mirror

MIRROR_HITS: list = []


class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        MIRROR_HITS.append(self.path)
        super().do_GET()


def start_mirror():
    root = WORK / "mirror"
    (root / f"v{N26}").mkdir(parents=True, exist_ok=True)
    files = ["index.json", "index.tab"] + [f"v{N26}/SHASUMS256.txt{x}" for x in ("", ".asc", ".sig")]
    files += [f"v{N26}/node-v{N26}-{x}" for x in {"linux": ["linux-x64.tar.xz", "linux-x64.tar.gz"],
              "macos": ["darwin-arm64.tar.xz", "darwin-arm64.tar.gz"], "windows": ["win-x64.zip", "win-x64.7z"]}[OS]]
    for f in files:
        fetch(f"https://nodejs.org/dist/{f}", root / f)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 8765), functools.partial(Handler, directory=str(root)))
    threading.Thread(target=server.serve_forever, daemon=True).start()


def mirror_env(tool):
    m = "http://127.0.0.1:8765"
    return env(tool, "hi", extra={"VFOX_NODEJS_MIRROR": m, "MISE_NODE_MIRROR_URL": m, "NODEJS_ORG_MIRROR": m + "/",
                                  "FNM_NODE_DIST_MIRROR": m, "NVM_NODEJS_ORG_MIRROR": m, "NO_PROXY": "127.0.0.1"})


def steps(tool):
    act = rc_text(tool, "default")
    cmds = {
        "vfox": ["vfox add nodejs", f"vfox install nodejs@{N26}", f"vfox use -g nodejs@{N26}"],
        "mise": [f"mise use -g node@{N26}"],
        "asdf": ["asdf plugin add nodejs https://github.com/asdf-vm/asdf-nodejs.git", f"asdf install nodejs {N26}", f"asdf set -u nodejs {N26}"],
        "proto": [f"proto install node {N26} --pin=user"],
        "fnm": [f"fnm install {N26}"],
        "nvm": [f"nvm install {N26}"],
    }[tool]
    return [act, *cmds]


def mirrored(tool, body):
    """Run install commands with the mirror variables set."""
    rc = rc_file(tool, "default", "hi")
    e = mirror_env(tool)
    h = home(tool, "hi")
    stem = "m" + hashlib.md5(body.encode()).hexdigest()[:8]
    if WIN:
        script = h / f"{stem}.ps1"
        script.write_text(f". '{rc}'\n{body}\nexit $LASTEXITCODE\n", encoding="utf-8")
        cmd = [PWSH, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)]
    else:
        script = h / f"{stem}.sh"
        script.write_text(body + "\n")
        pre = f'. "{h}/.nvm/nvm.sh" --no-use; ' if tool == "nvm" else ""
        cmd = [BASH, "--noprofile", "--norc", "-c", f'{pre}. "{script}"']
    return cmd, e


def m_install():
    start_mirror()
    ready = []
    for tool in [t for t in ("vfox", "mise", "asdf", "proto", "fnm", "nvm") if t in TOOLS]:
        def first():
            h = home(tool, "hi")
            shutil.rmtree(h, ignore_errors=True)
            h.mkdir(parents=True)
            if tool == "proto":
                m = "http://127.0.0.1:8765"
                (h / ".prototools").write_text(f'[tools.node]\ndist-url = "{m}/v{{version}}/{{file}}"\nindex-url = "{m}/index.json"\n')
            if tool == "nvm":
                run(["git", "clone", "-q", "--depth", "1", "--branch", V["nvm"], "https://github.com/nvm-sh/nvm.git", str(h / ".nvm")], env(tool, "hi"))
            lines = steps(tool)
            notes["steps"][tool] = lines
            # the rc line is evaluated first, the way a new terminal would
            body = "\n".join(lines) + ("\n$null = prompt\nnode --version" if WIN else "\n" + BASH_PRELUDE + "\n_prompt\nhash -r\nnode --version")
            rc = rc_file("none", "default")
            cmd, e = mirrored(tool, body)
            e["GITHUB_TOKEN"] = os.environ.get("GITHUB_TOKEN", "")
            if not WIN:
                cmd = [BASH, "--noprofile", "--rcfile", str(rc), "-i", "-c", f'. "{h}/first.sh"']
                (h / "first.sh").write_text(body + "\n")
            else:
                (h / "install.ps1").write_text(body + "\n", encoding="utf-8")
                cmd = [PWSH, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(h / "install.ps1")]
            p = run(cmd, e)
            if f"v{N26}" not in p.stdout:
                raise RuntimeError(p.stdout[-1500:] + p.stderr[-1500:])
        if guard(f"first install {tool}", first):
            ready.append(tool)
    for i in range(10):
        random.shuffle(ready)
        for tool in list(ready):
            def one():
                h = home(tool, "hi")
                un, clear, ins = {
                    "vfox": (f"vfox uninstall nodejs@{N26}", [], f"vfox install nodejs@{N26}"),
                    "mise": (f"mise uninstall node@{N26}", [".mise-cache", "AppData/Local/mise/downloads" if WIN else ".local/share/mise/downloads"],
                             f"mise install node@{N26}"),
                    "asdf": (f"asdf uninstall nodejs {N26}", [".asdf/downloads"], f"asdf install nodejs {N26}"),
                    "proto": (f"proto uninstall node {N26} --yes", [".proto/temp"], f"proto install node {N26}"),
                    "fnm": (f"fnm uninstall {N26}", [], f"fnm install {N26}"),
                    "nvm": (f"nvm deactivate; nvm unalias default; nvm uninstall {N26}", [".nvm/.cache"], f"nvm install {N26}"),
                }[tool]
                def reset():
                    run(*mirrored(tool, un), check=False)
                    for c in clear:
                        shutil.rmtree(h / c, ignore_errors=True)

                reset()
                cmd, e = mirrored(tool, ins)
                before = len(MIRROR_HITS)
                t = time.perf_counter()
                run(cmd, e)
                ms = (time.perf_counter() - t) * 1000
                hits = MIRROR_HITS[before:]
                if not any(f"node-v{N26}-" in x for x in hits):
                    raise RuntimeError(f"{tool} did not download from the mirror: {hits}")
                notes["downloads"][tool] = sorted(set(hits))
                add("install", "node", tool, "default", ms)
                if not WIN:  # on Windows the wrapper process is pwsh itself, so its peak would say nothing about the tool
                    reset()
                    add("mem_install", "node", tool, "default", peak_rss(cmd, e, str(h)))

            if not guard(f"install {tool} #{i}", one):
                ready.remove(tool)


# ---------------------------------------------------------------- main

def quantile(s, q_):
    i = (len(s) - 1) * q_
    lo, hi = int(i), -int(-i // 1)
    return s[lo] + (s[hi] - s[lo]) * (i - lo)


def write_results():
    OUT.mkdir(parents=True, exist_ok=True)
    results: dict = {}
    for (metric, eco, tool, variant), xs in sorted(samples.items()):
        s = sorted(xs)
        results.setdefault(metric, {}).setdefault(eco, {}).setdefault(tool, {})[variant] = {
            "median": round(statistics.median(s), 2), "p25": round(quantile(s, 0.25), 2), "p75": round(quantile(s, 0.75), 2),
            "min": round(s[0], 2), "max": round(s[-1], 2), "n": len(s)}
    with open(OUT / "samples.tsv", "w", encoding="utf-8") as f:
        for key, xs in sorted(samples.items()):
            for x in xs:
                f.write("\t".join(key) + f"\t{x:.4f}\n")
    meta = {"os": OS, "platform": platform.platform(), "machine": platform.machine(), "cpus": os.cpu_count(),
            "image": f"{os.environ.get('ImageOS', '')} {os.environ.get('ImageVersion', '')}",
            "runUrl": "{}/{}/actions/runs/{}".format(os.environ.get("GITHUB_SERVER_URL"), os.environ.get("GITHUB_REPOSITORY"), os.environ.get("GITHUB_RUN_ID"))}
    (OUT / "results.json").write_text(json.dumps({"meta": meta, "results": results, "unsupported": UNSUPPORTED,
                                                  "notes": notes, "failures": failures}, indent=1), encoding="utf-8")


def versions():
    for tool in READY:
        cmd = {"sdkman": "sdk version", "nvm": "nvm --version"}.get(tool, f"{tool} --version")
        guard(f"version {tool}", lambda: notes["versions"].__setitem__(tool, sh(tool, cmd).stdout.strip()[-200:]))
        for eco in ECOS[tool]:
            def one():
                p = run([direct_binary(tool, eco), "--version" if eco == "node" else "-version"], env(tool))
                notes["versions"][f"{tool}/{eco}"] = (p.stdout + p.stderr).strip().splitlines()[0]
            guard(f"version {tool} {eco}", one)
    shell = [PWSH, "-NoProfile", "-Command", "$PSVersionTable.PSVersion.ToString()"] if WIN else [BASH, "--version"]
    notes["versions"]["shell"] = subprocess.run(shell, capture_output=True, text=True).stdout.splitlines()[0]


READY: list = []
WORK.mkdir(parents=True, exist_ok=True)
log("download tools")
download_tools()
JAVA = java_versions()
home("none").mkdir(parents=True, exist_ok=True)
for t in TOOLS:
    log(f"setup {t}")
    if guard(f"setup {t}", install_versions, t) and guard(f"projects {t}", make_projects, t):
        READY.append(t)
make_projects("none")
versions()

SWITCHERS = [("vfox", "default"), ("mise", "default"), ("asdf", "default"), ("sdkman", "default"), ("sdkman", "nohealthcheck"),
             ("proto", "default"), ("proto", "activate"), ("fnm", "default"), ("nvm", "default")]
HOOKERS = [("vfox", "default"), ("mise", "default"), ("mise", "chpwdonly"), ("mise", "shims"), ("asdf", "default"),
           ("sdkman", "default"), ("sdkman", "autoenv"), ("sdkman", "autoenv-nohc"), ("proto", "default"),
           ("proto", "activate"), ("fnm", "default"), ("nvm", "default"), ("none", "default")]
QUERIES = [("vfox", "default"), ("mise", "default"), ("asdf", "default"), ("sdkman", "default"), ("sdkman", "nohealthcheck"),
           ("proto", "default"), ("fnm", "default"), ("nvm", "default")]
dead = set()
for label, fn, matrix in (("switch", m_switch, SWITCHERS), ("hook", m_hook, HOOKERS), ("query", m_query, QUERIES)):
    for r in range(ROUNDS):
        order = [(t, v, e) for t, v in matrix if t in READY or t == "none"
                 for e in (["node", "java"] if t == "none" else ECOS[t]) if not (v.startswith("autoenv") and e != "java")]
        random.shuffle(order)
        for t, v, e in order:
            if (label, t, v, e) not in dead:
                log(f"{label} r{r} {t} {v} {e}")
                if not guard(f"{label} {t} {v} {e}", fn, t, v, e):
                    dead.add((label, t, v, e))
    write_results()
log("startup")
guard("startup", m_startup)
write_results()
for t in READY:
    for e in ECOS[t]:
        log(f"exec {t} {e}")
        guard(f"exec {t} {e}", m_exec, t, e)
        guard(f"memory {t} {e}", m_memory, t, e)
    write_results()
log("size")
m_size()
log("remote")
guard("remote", m_remote)
write_results()
log("install")
guard("install", m_install)
write_results()
log(f"done, {len(failures)} failures")

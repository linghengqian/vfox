"""Measure prototype speedups of vfox against the same main commit on one machine.

Run from the root of a vfox checkout that has this directory at bench/perf:

    BENCH_WORK=<empty dir> python -I bench/perf/bench.py <output-dir>

Every variant is built from the checked-out commit plus one patch. Runs are interleaved in random order, and each
variant is compared with main inside the same round. Nothing outside $BENCH_WORK is written (on Windows,
`vfox use -g` also writes the user PATH, so use a throwaway machine).
"""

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
import threading
import time
import urllib.request
from pathlib import Path

OS = {"Linux": "linux", "Darwin": "macos", "Windows": "windows"}[platform.system()]
WIN = OS == "windows"
EXE = ".exe" if WIN else ""
SRC = Path.cwd()
HERE = SRC / "bench" / "perf"
OUT = Path(sys.argv[1]).resolve()
WORK = Path(os.environ["BENCH_WORK"]).resolve()
ROUNDS = int(os.environ.get("BENCH_ROUNDS", "200"))
NODE = "24.24.0"
SH = "pwsh" if WIN else "bash"
HOOK_VARIANTS = ["main", "legacy", "lazy", "gc", "pgo", "combo"]
PATCHES = {"main": [], "legacy": ["legacy"], "lazy": ["lazy"], "gc": ["gc"], "pgo": [], "gzip": ["gzip"],
           "combo": ["legacy", "gc", "gzip"]}
USE_PGO = {"pgo", "combo"}
BASE_PLUGINS = ["nodejs", "java", "golang", "python", "deno"]
MORE_PLUGINS = ["ruby", "flutter", "dotnet", "php", "zig", "maven", "gradle", "kotlin", "dart", "bun", "scala"]

samples: dict = {}
notes: dict = {"outputs": {}, "legacyPlugins": {}}


def log(msg):
    print(f"== {msg}", flush=True)


def sh(cmd, cwd=None, env=None, check=True):
    p = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, errors="replace",
                       stdin=subprocess.DEVNULL, timeout=1800)
    if check and p.returncode != 0:
        raise RuntimeError(f"{cmd} -> {p.returncode}\n{p.stdout[-2000:]}\n{p.stderr[-3000:]}")
    return p


# ---------------------------------------------------------------- build

def binary(variant):
    return WORK / "bin" / f"vfox-{variant}{EXE}"


def build(variant, patches, pgo="off"):
    tree = WORK / "src" / variant
    sh(["git", "worktree", "add", "--force", "--detach", str(tree), "HEAD"], cwd=SRC)
    for name in patches:
        sh(["git", "apply", "--ignore-whitespace", str(HERE / f"{name}.patch")], cwd=tree)
    if variant == "prof":
        shutil.copy(HERE / "prof.go.txt", tree / "zz_prof.go")
    sh(["go", "build", "-trimpath", "-ldflags", "-s -w", f"-pgo={pgo}", "-o", str(binary(variant)), "."], cwd=tree,
       env={**os.environ, "CGO_ENABLED": "0"})


# ---------------------------------------------------------------- environment

HOME = WORK / "home"


def env(session, extra=None):
    e = {"HOME": str(HOME), "LANG": "C.UTF-8", "TERM": "dumb", "__VFOX_SHELL": SH, "__VFOX_PID": str(os.getpid()),
         "__VFOX_CURTMPPATH": str(HOME / ".vfox" / "tmp" / session)}
    if WIN:
        for k in ("SystemRoot", "SystemDrive", "ComSpec", "PATHEXT", "ProgramFiles", "ProgramFiles(x86)", "ProgramData",
                  "windir", "NUMBER_OF_PROCESSORS", "PROCESSOR_ARCHITECTURE", "OS"):
            if k in os.environ:
                e[k] = os.environ[k]
        sr = os.environ["SystemRoot"]
        e["PATH"] = os.pathsep.join([rf"{sr}\System32", sr])
        e.update(USERPROFILE=str(HOME), APPDATA=str(HOME / "AppData/Roaming"), LOCALAPPDATA=str(HOME / "AppData/Local"),
                 TEMP=str(HOME / "AppData/Local/Temp"), TMP=str(HOME / "AppData/Local/Temp"))
    else:
        e["PATH"] = "/usr/bin:/bin"
    e.update(extra or {})
    return e


def vfox(*args, variant="main", cwd=None, extra=None):
    token = {"GITHUB_TOKEN": os.environ.get("GITHUB_TOKEN", "")}
    return sh([str(binary(variant)), *args], cwd=cwd or HOME / "plain", env=env("setup", {**token, **(extra or {})}))


def retry(fn):
    for attempt in range(4):
        try:
            return fn()
        except Exception:
            if attempt == 3:
                raise
            time.sleep(15)


def setup():
    for d in ("plain", "legacy", "AppData/Roaming", "AppData/Local/Temp"):
        (HOME / d).mkdir(parents=True, exist_ok=True)
    (HOME / "legacy" / ".nvmrc").write_text(f"v{NODE}\n")
    for name in BASE_PLUGINS:
        retry(lambda: vfox("add", name))
    for sdk in (f"nodejs@{NODE}", "golang@1.27.3", "java@21-tem"):
        retry(lambda: vfox("install", sdk))
    for name in ("nodejs", "golang", "java"):
        found = sorted((HOME / ".vfox" / "cache" / name).glob("v-*"))
        vfox("use", "-g", f"{name}@{found[-1].name[2:]}")


# ---------------------------------------------------------------- hook measurements

SCENARIOS = {
    "hook_hit": ("plain", ["env", "-s", SH]),
    "hook_miss": ("plain", ["env", "-s", SH]),
    "hook_legacy": ("legacy", ["env", "-s", SH]),
    "activate": ("plain", ["activate", SH]),
    "current": ("plain", ["current"]),
    "current_nodejs": ("plain", ["current", "nodejs"]),
}


def call(variant, scenario, phase):
    cwd, args = SCENARIOS[scenario]
    session = f"{phase}-{variant}-{scenario}"
    if scenario == "hook_miss":
        (HOME / ".vfox" / "tmp" / session / "env-state.json").unlink(missing_ok=True)
    e = env(session)
    cmd = [str(binary(variant)), *args]
    start = time.perf_counter()
    p = subprocess.run(cmd, cwd=HOME / cwd, env=e, capture_output=True, stdin=subprocess.DEVNULL, timeout=120)
    ms = (time.perf_counter() - start) * 1000
    if p.returncode != 0:
        raise RuntimeError(f"{cmd} -> {p.returncode} {p.stderr[-2000:]}")
    return ms, p.stdout, session


def check_outputs(phase):
    """Every variant must print what main prints (session directory and binary path aside)."""
    for scenario in SCENARIOS:
        seen = {}
        for v in HOOK_VARIANTS:
            _, out, session = call(v, scenario, phase)
            text = out.decode(errors="replace").replace("\\", "/").replace(session, "SESSION")
            text = text.replace(f"vfox-{v}{EXE}", "vfox")
            if scenario == "activate":
                # activate merges tools in the order their goroutines finish, on main too: compare PATH as a set.
                text = re.sub(r"""PATH(=|\s*=\s*)(["'])(.*?)\2""",
                              lambda m: "PATH=" + " ".join(sorted(re.split("[:;]", m.group(3)))), text)
            seen[v] = text
        notes["outputs"][f"{phase}/{scenario}"] = {v: ("same" if t == seen["main"] else "DIFFERENT") for v, t in seen.items()}
        for v, t in seen.items():
            if t != seen["main"]:
                print(f"!! {phase}/{scenario}: {v} differs\n--- main\n{seen['main'][:1500]}\n--- {v}\n{t[:1500]}")


def hooks(phase):
    record = HOME / ".vfox" / ".legacy_filenames"
    notes["legacyPlugins"][phase] = record.read_text().split("\n") if record.exists() else []
    check_outputs(phase)
    jobs = [(v, s) for v in HOOK_VARIANTS for s in SCENARIOS]
    for r in range(ROUNDS + 3):
        random.shuffle(jobs)
        for v, s in jobs:
            ms = call(v, s, phase)[0]
            if r >= 3:
                samples.setdefault((phase, s, "ms", v), []).append(ms)
        if r % 25 == 0:
            log(f"{phase} round {r}")
    if not WIN:
        for _ in range(20):
            random.shuffle(jobs)
            for v, s in jobs:
                if s not in ("hook_hit", "hook_miss"):
                    continue
                cwd, args = SCENARIOS[s]
                session = f"{phase}-{v}-{s}"
                if s == "hook_miss":
                    (HOME / ".vfox" / "tmp" / session / "env-state.json").unlink(missing_ok=True)
                samples.setdefault((phase, s, "rss", v), []).append(peak_rss([str(binary(v)), *args], env(session), HOME / cwd))


def peak_rss(cmd, e, cwd):
    flag = ["-l"] if OS == "macos" else ["-f", "%M"]
    p = sh(["/usr/bin/time", *flag, *cmd], env=e, cwd=cwd)
    if OS == "macos":
        return int(re.search(r"(\d+)\s+maximum resident set size", p.stderr).group(1))
    return int(p.stderr.strip().splitlines()[-1]) * 1024


# ---------------------------------------------------------------- install through a local mirror (tar.gz only)

class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def installs():
    root = WORK / "mirror"
    (root / f"v{NODE}").mkdir(parents=True, exist_ok=True)
    asset = {"linux": "linux-x64", "macos": "darwin-arm64"}[OS]
    for f in ("index.json", f"v{NODE}/SHASUMS256.txt", f"v{NODE}/node-v{NODE}-{asset}.tar.gz"):
        urllib.request.urlretrieve(f"https://nodejs.org/dist/{f}", root / f)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 8765), functools.partial(Handler, directory=str(root)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    mirror = {"VFOX_NODEJS_MIRROR": "http://127.0.0.1:8765/", "NO_PROXY": "127.0.0.1"}
    jobs = ["main", "gzip"]
    for r in range(31):
        random.shuffle(jobs)
        for v in jobs:
            vfox("uninstall", f"nodejs@{NODE}", variant=v)
            start = time.perf_counter()
            vfox("install", f"nodejs@{NODE}", variant=v, extra=mirror)
            ms = (time.perf_counter() - start) * 1000
            if r:
                samples.setdefault(("install", "node", "ms", v), []).append(ms)
        log(f"install round {r}")
    server.shutdown()


# ---------------------------------------------------------------- results

def median_ci(xs, n=2000):
    rnd = random.Random(1)
    meds = sorted(statistics.median(rnd.choices(xs, k=len(xs))) for _ in range(n))
    return [round(meds[int(n * 0.025)], 3), round(meds[int(n * 0.975)], 3)]


def quantile(s, q):
    i = (len(s) - 1) * q
    lo = int(i)
    hi = min(lo + 1, len(s) - 1)
    return s[lo] + (s[hi] - s[lo]) * (i - lo)


def write_results():
    OUT.mkdir(parents=True, exist_ok=True)
    results = []
    for (phase, scenario, unit, v), xs in sorted(samples.items()):
        s = sorted(xs)
        row = {"phase": phase, "scenario": scenario, "unit": unit, "variant": v, "n": len(s),
               "median": round(statistics.median(s), 3), "ci95": median_ci(s),
               "p25": round(quantile(s, 0.25), 3), "p75": round(quantile(s, 0.75), 3)}
        base = samples.get((phase, scenario, unit, "main"))
        if v != "main" and base and len(base) == len(xs):
            diff = [a - b for a, b in zip(xs, base)]
            row["diffMedian"] = round(statistics.median(diff), 3)
            row["diffCi95"] = median_ci(diff)
        results.append(row)
    with open(OUT / "samples.tsv", "w", encoding="utf-8") as f:
        for key, xs in sorted(samples.items()):
            for x in xs:
                f.write("\t".join(key) + f"\t{x:.4f}\n")
    meta = {"os": OS, "platform": platform.platform(), "machine": platform.machine(), "cpus": os.cpu_count(),
            "image": f"{os.environ.get('ImageOS', '')} {os.environ.get('ImageVersion', '')}", "rounds": ROUNDS,
            "base": sh(["git", "log", "-1", "--format=%H", "HEAD~1"], cwd=SRC).stdout.strip(),
            "go": sh(["go", "version"]).stdout.strip(),
            "runUrl": "{}/{}/actions/runs/{}".format(os.environ.get("GITHUB_SERVER_URL"), os.environ.get("GITHUB_REPOSITORY"), os.environ.get("GITHUB_RUN_ID"))}
    (OUT / "results.json").write_text(json.dumps({"meta": meta, "results": results, "notes": notes}, indent=1), encoding="utf-8")
    for row in results:
        print(row["phase"], row["scenario"], row["unit"], row["variant"], row["median"], row["ci95"],
              row.get("diffMedian", ""), row.get("diffCi95", ""))


def train_pgo():
    build("prof", ["prof"])
    profiles = WORK / "prof"
    profiles.mkdir(parents=True, exist_ok=True)
    for scenario, n in (("hook_hit", 300), ("hook_miss", 150)):
        cwd, args = SCENARIOS[scenario]
        session = f"train-{scenario}"
        for _ in range(n):
            if scenario == "hook_miss":
                (HOME / ".vfox" / "tmp" / session / "env-state.json").unlink(missing_ok=True)
            sh([str(binary("prof")), *args], cwd=HOME / cwd, env=env(session, {"VFOX_PPROF": str(profiles)}))
    merged = WORK / "default.pgo"
    with open(merged, "wb") as f:
        subprocess.run(["go", "tool", "pprof", "-proto", str(binary("prof")), *map(str, profiles.glob("*.pb"))],
                       stdout=f, check=True)
    return str(merged)


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    log("build")
    for v, patches in PATCHES.items():
        if v not in USE_PGO:
            build(v, patches)
    log("setup")
    setup()
    log("pgo")
    profile = train_pgo()
    for v in sorted(USE_PGO):
        build(v, PATCHES[v], profile)
    hooks("plugins5")
    write_results()
    for name in MORE_PLUGINS:
        retry(lambda: vfox("add", name))
    hooks("plugins16")
    write_results()
    if not WIN:
        installs()
    write_results()


main()

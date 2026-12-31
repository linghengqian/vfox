# Version manager benchmark

vfox, mise, asdf, SDKMAN!, proto, fnm and nvm on GitHub-hosted Ubuntu, Windows Server and macOS runners.
`bench/bench.py` installs every tool under its own temporary HOME, wires it in as its install guide describes and
measures version switching, prompt hooks, shell startup, execution overhead, memory, size and installation through a
local mirror. Results are uploaded as workflow artifacts. Runners are shared virtual machines: compare tools only
within one job.

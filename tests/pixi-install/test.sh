#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 CERN for the benefit of the SHiP Collaboration
#
# SPDX-License-Identifier: LGPL-3.0-or-later

# Checks actions/pixi-install/install.sh against a channel whose downloads
# break off: it gets past that, gives up in the end, and doesn't retry errors
# that another attempt can't fix. Needs pixi and python3.
#
# How often pixi itself tries a download depends on its version, so a wrapper
# around pixi mends the channel just before a given attempt.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
install=$here/../../actions/pixi-install/install.sh
pixi=$(command -v pixi)
workdir=$(mktemp -d)
server=
stop() {
  [ -z "$server" ] || { kill "$server" && wait "$server" || true; } 2>/dev/null
  server=
}
trap 'stop; rm -rf "$workdir"' EXIT

# Starts the channel with empty caches. Downloads work from attempt $1 on.
start() {
  stop
  rm -rf "${workdir:?}"/*
  export PIXI_HOME=$workdir/home PIXI_CACHE_DIR=$workdir/cache
  python3 "$here/flaky_channel.py" 8799 "$workdir/ws" >"$workdir/server.log" 2>&1 &
  server=$!
  for _ in $(seq 50); do
    grep -q serving "$workdir/server.log" && break
    sleep 0.1
  done
  "$pixi" lock --manifest-path "$workdir/ws/pixi.toml" >/dev/null 2>&1

  touch "$workdir/ws/broken" "$workdir/calls"
  mkdir "$workdir/bin"
  cat >"$workdir/bin/pixi" <<EOF
#!/usr/bin/env bash
echo >>"$workdir/calls"
[ "\$(wc -l <"$workdir/calls")" -lt "$1" ] || rm -f "$workdir/ws/broken"
exec "$pixi" "\$@"
EOF
  chmod +x "$workdir/bin/pixi"
}

# Runs install.sh; sets status, and attempts to how often it ran pixi.
run() {
  status=0
  PATH=$workdir/bin:$PATH ENVIRONMENTS=default MANIFEST=$workdir/ws/pixi.toml \
    DELAY=0 ATTEMPTS=3 "$install" >"$workdir/log" 2>&1 || status=$?
  attempts=$(wc -l <"$workdir/calls")
}

check() {
  if [ "$2" != "$3" ]; then
    echo "FAIL ($1): got $2, expected $3"
    cat "$workdir/log"
    exit 1
  fi
}

start 3
run
check "recovers: exit status" "$status" 0
check "recovers: attempts" "$attempts" 3
[ -f "$workdir/ws/.pixi/envs/default/share/flaky" ] || { echo "FAIL: not installed"; exit 1; }

start 100
run
check "gives up: exit status" "$status" 1
check "gives up: attempts" "$attempts" 3

start 1
sed -i 's/^flaky = .*/flaky = ">=2"/' "$workdir/ws/pixi.toml"
run
check "outdated lock file: exit status" "$status" 1
check "outdated lock file: attempts" "$attempts" 1

start 1
sed -i 's/flaky-1.0-0/flaky-1.0-1/' "$workdir/ws/pixi.lock"
run
check "deleted package: exit status" "$status" 1
check "deleted package: attempts" "$attempts" 1

echo "pixi-install: all checks passed"

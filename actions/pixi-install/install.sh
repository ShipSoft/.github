#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 CERN for the benefit of the SHiP Collaboration
#
# SPDX-License-Identifier: LGPL-3.0-or-later

# Installs the locked pixi environments named in $ENVIRONMENTS (separated by
# spaces), trying again if a download fails. Packages that did arrive stay in
# pixi's cache, so another attempt only fetches the rest. pixi 0.86 tried a
# broken-off download three times itself, 0.87.0 doesn't.
#
# Only network errors are worth another attempt. Anything else, such as an
# outdated lock file or a package that is gone from the channel (404), fails at
# once.
#
#   MANIFEST   the pixi.toml or its directory (default: the current directory)
#   ATTEMPTS   attempts per environment (default 5)
#   DELAY      seconds before the second attempt, doubled each time (default 5)
set -euo pipefail

: "${ENVIRONMENTS:?}"
manifest=()
[ -z "${MANIFEST:-}" ] || manifest=(--manifest-path "$MANIFEST")
attempts=${ATTEMPTS:-5}

# What pixi prints for a dropped connection, a timeout or a server error.
network_error='error (reading a body|decoding response body|sending request)'
network_error+='|stream error|connection (reset|refused|closed)|timed out'
network_error+='|HTTP status server error|429 Too Many Requests'

log=$(mktemp)
trap 'rm -f "$log"' EXIT

for environment in $ENVIRONMENTS; do
  delay=${DELAY:-5}
  for ((attempt = 1; ; attempt++)); do
    echo "::group::pixi install --locked -e $environment (attempt $attempt of $attempts)"
    status=0
    pixi install --locked -e "$environment" "${manifest[@]}" 2>&1 | tee "$log" || status=$?
    echo "::endgroup::"
    [ "$status" -ne 0 ] || break
    if ! grep -qE "$network_error" "$log"; then
      echo "::error::pixi install failed, and not because of the network"
      exit "$status"
    fi
    if [ "$attempt" -ge "$attempts" ]; then
      echo "::error::pixi install failed $attempts times because of the network"
      exit "$status"
    fi
    echo "::warning::A download failed, trying again in $delay s"
    sleep "$delay"
    delay=$((delay * 2))
  done
done

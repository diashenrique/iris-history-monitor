#!/usr/bin/env bash
# Prepare the same public IRIS Community 2026.1 image for docker run and docker build.
set -euo pipefail
: "${IRIS_IMAGE:?Set the local CI image tag}"
digest=sha256:228654b169301774a7afa5450d4238fd3f3bae1a5be6a6ca3336e38144cdbdd1
# An optional anonymous mirror must preserve the original manifest digest.
source_ref="${IRIS_MIRROR:-docker.io/intersystemsdc/iris-community}@$digest"

if ! docker image inspect "$source_ref" >/dev/null 2>&1; then
  # Do not depend on a runner's saved Hub credentials or pass any secrets to PRs.
  config=$(mktemp -d)
  trap 'rm -rf -- "$config"' EXIT
  for attempt in 1 2 3 4; do
    echo "Pulling $source_ref ($attempt/4)"
    if timeout -k 10s 240s docker --config "$config" pull "$source_ref" >"$config/pull.log" 2>&1; then
      break
    else
      rc=$?
    fi
    tail -n 8 "$config/pull.log" >&2
    # Retry only temporary registry/network errors, never a bad tag, denied pull or test.
    if (( attempt == 4 )) || grep -Eiq '(^|[^[:alnum:]])(401|403)([^[:alnum:]]|$)|unauthorized|incorrect username or password|authentication required|manifest unknown|denied:' "$config/pull.log"; then
      exit "$rc"
    fi
    if (( rc != 124 )) && ! grep -Eiq '(^|[^[:alnum:]])(429|500|502|503|504)([^[:alnum:]]|$)|too many requests|toomanyrequests|timed? ?out|connection reset|temporary failure|unexpected EOF' "$config/pull.log"; then
      exit "$rc"
    fi
    delay=$(( (15 << (attempt - 1)) + RANDOM % 10 ))
    echo "Temporary pull failure. Retrying in ${delay}s." >&2
    sleep "$delay"
  done
fi

# Use a local name so a build cannot fall back to a mutable Hub tag.
docker image tag "$source_ref" "$IRIS_IMAGE"

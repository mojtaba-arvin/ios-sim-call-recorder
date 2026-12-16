#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "x86_64" ]]; then
  echo "Docker Desktop setup requires an Intel macOS runner." >&2
  exit 1
fi

: "${RUNNER_TEMP:=${TMPDIR:-/tmp}}"
dmg="$RUNNER_TEMP/Docker.dmg"
mount_point="/Volumes/Docker"
mounted=0

cleanup() {
  if [[ "$mounted" -eq 1 ]]; then
    sudo hdiutil detach "$mount_point" -quiet || true
  fi
  rm -f "$dmg"
}
trap cleanup EXIT

docker_app="/Applications/Docker.app"
if [[ ! -d "$docker_app" && ! -d "$HOME/Applications/Docker.app" ]]; then
  echo "Downloading official Docker Desktop Intel image with bounded retries..."
  curl --fail --location --retry 1 --retry-delay 5 --connect-timeout 30 --max-time 600 --progress-bar \
    "https://desktop.docker.com/mac/main/amd64/Docker.dmg" \
    --output "$dmg"
  ls -lh "$dmg"

  echo "Mounting Docker Desktop image..."
  sudo hdiutil attach "$dmg" -nobrowse -quiet
  mounted=1

  echo "Installing Docker Desktop..."
  sudo "$mount_point/Docker.app/Contents/MacOS/install" --accept-license --user="$USER"

  sudo hdiutil detach "$mount_point" -quiet
  mounted=0
  rm -f "$dmg"
fi

if [[ ! -d "$docker_app" ]]; then
  docker_app="$HOME/Applications/Docker.app"
fi
if [[ ! -d "$docker_app" ]]; then
  echo "Docker.app was not installed in the expected locations." >&2
  ls -la /Applications || true
  ls -la "$HOME/Applications" || true
  exit 1
fi

echo "Launching Docker Desktop..."
open "$docker_app"

for attempt in $(seq 1 60); do
  if python3 - <<'PY'
import subprocess
import sys

try:
    for command in (["docker", "desktop", "status"], ["docker", "info"]):
        subprocess.run(command, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
    raise SystemExit(1)
PY
  then
    echo "Docker Desktop is ready."
    docker version
    docker context ls
    exit 0
  fi
  sleep 3
done

echo "Docker Desktop did not become ready within five minutes." >&2
docker version || true
docker info || true
docker context ls || true
ls -la "$HOME/.docker/run" || true
exit 1

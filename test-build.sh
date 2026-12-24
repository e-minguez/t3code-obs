#!/usr/bin/env bash
# Build, lint, install and start a package in an openSUSE container, the way
# OBS would: sources come from obs-service-download_files, build has no network.
# Usage: ./test-build.sh <leap:16.1|tumbleweed> <t3code|t3code-nightly|t3code-cli>
set -euo pipefail
distro="${1:?distro}" package="${2:?package}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tag="${distro//:/-}"
binary=t3code
if [[ "$package" == t3code-cli ]]; then binary=t3; fi
version="$(awk '$1 == "Version:" {print $2; exit}' "$root/$package/$package.spec")"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/t3code-obs"
sources="$cache/sources/$package-$version"
work="$cache/build/$package-$tag"
run=(podman run --rm --security-opt label=disable)
build_image="localhost/t3code-obs-build:$tag"
start_image="localhost/t3code-obs-start:$tag"
mkdir -p "$cache/sources" "$work"

podman build -q -t "$build_image" - >/dev/null <<DOCKER &
FROM registry.opensuse.org/opensuse/$distro
RUN zypper -n ref && zypper -n in --no-recommends rpm-build rpmlint binutils \
  desktop-file-utils hicolor-icon-theme unzip xz tar gzip gawk findutils systemd-rpm-macros \
  obs-service-download_files build
DOCKER
build_pid=$!
# Only the test harness: package dependencies must be pulled in by the package
podman build -q -t "$start_image" - >/dev/null <<DOCKER
FROM registry.opensuse.org/opensuse/$distro
RUN zypper -n ref && zypper -n in --no-recommends xorg-x11-server-Xvfb dbus-1-daemon
DOCKER
wait "$build_pid"

# Sources are shared between distros: download once, then move into place
(
  flock 9
  if [[ ! -d "$sources" ]]; then
    tmp="$(mktemp -d "$cache/sources/tmp.XXXXXX")"
    "${run[@]}" -v "$root/$package:/spec:ro" -v "$tmp:/out" "$build_image" bash -ec "
      mkdir /tmp/s; cd /tmp/s
      # File name as left behind by the obs_scm service on the server
      cp /spec/$package.spec _service:obs_scm:$package.spec
      /usr/lib/obs/service/download_files --outdir /out"
    chmod 755 "$tmp"
    mv "$tmp" "$sources"
  fi
) 9>"$cache/sources/.lock"

echo "== build ($distro)"
# Fast payload compression for the test only, OBS uses the distro default
"${run[@]}" --network none -v "$root/$package:/spec:ro" -v "$sources:/src:ro" \
  -v "$work:/out" "$build_image" bash -ec "
  rpmbuild -ba --define '_sourcedir /src' --define '_rpmdir /out' --define '_srcrpmdir /out' \
    --define '_rpmfilename %%{NAME}.%%{ARCH}.rpm' --define '_binary_payload w1T0.zstdio' \
    /spec/$package.spec >/out/build.log 2>&1 || { tail -50 /out/build.log; exit 1; }
  ls -l /out/*.rpm"

"${run[@]}" --network none -v "$work:/out" "$build_image" \
  bash -c "rpmlint /out/$package.x86_64.rpm" >"$work/rpmlint.log" 2>&1 &
lint_pid=$!

rc=0
"${run[@]}" --shm-size 1g -v "$work:/out:ro" "$start_image" bash -ec "
  zypper -nq --no-gpg-checks in --no-recommends /out/$package.x86_64.rpm >/tmp/zypper.log 2>&1 ||
    { tail -30 /tmp/zypper.log; exit 1; }
  rpm -V $package
  if ldd /usr/lib64/$package/$binary | grep 'not found'; then exit 1; fi
  useradd -m t
  if [[ $binary == t3 ]]; then
    su t -c 'timeout 25 t3 serve' >/tmp/app.log 2>&1 &
    sleep 15
    curl -fsS -o /dev/null -w 'web app: HTTP %{http_code}\n' http://127.0.0.1:3773/
    exit
  fi
  Xvfb :9 >/dev/null 2>&1 &
  sleep 2
  # --no-sandbox: the container does not allow nested user namespaces
  rc=0
  su t -c 'DISPLAY=:9 timeout 25 dbus-run-session $package --no-sandbox --disable-gpu' >/tmp/app.log 2>&1 || rc=\$?
  tail -25 /tmp/app.log
  [[ \$rc == 124 ]] || { echo \"exited with \$rc\"; exit 1; }" >"$work/start.log" 2>&1 || rc=$?

wait "$lint_pid" || true # rpmlint always reports errors for prebuilt binaries
echo "== rpmlint ($distro)"; grep -E 'Badness|badness' "$work/rpmlint.log" || tail -5 "$work/rpmlint.log"
echo "== start ($distro)"; cat "$work/start.log"
if [[ $rc != 0 ]]; then
  echo "FAILED: $package on $distro"
  exit 1
fi
echo "OK: $package on $distro"

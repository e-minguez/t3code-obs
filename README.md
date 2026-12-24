# T3 Code for openSUSE

RPM packages of [T3 Code](https://github.com/pingdotgg/t3code) for openSUSE Leap 16.1 and
Tumbleweed (x86_64), built on [build.opensuse.org](https://build.opensuse.org).

## Install

```sh
# Tumbleweed
sudo zypper ar -f https://download.opensuse.org/repositories/home:/eminguez:/t3code/openSUSE_Tumbleweed/ t3code
# Leap 16.1
sudo zypper ar -f https://download.opensuse.org/repositories/home:/eminguez:/t3code/16.1/ t3code

sudo zypper in t3code            # stable
sudo zypper in t3code-nightly    # nightly, can be installed next to stable
```

## Differences from the upstream .deb

- `libffmpeg.so` is replaced with Electron's own build without H.264/AAC, which OBS does not
  allow. H.264/AAC media does not play inside the app.
- The built-in updater is off. Updates come from zypper.
- `chrome-sandbox` is not setuid. The sandbox uses unprivileged user namespaces.
- Installed in `/usr/lib64/<package>` instead of `/opt`.

## How it works

1. `.github/workflows/update.yml` runs daily. `generate.sh` reads the latest upstream releases
   and renders `template/t3code.spec.in` into `t3code/` and `t3code-nightly/`.
2. The workflow pushes the result and triggers the OBS source services with a token.
3. OBS fetches the spec from this repo, downloads the sources, builds, signs and publishes.
   The build verifies the SHA-256 checksums.

Edit the template, not the generated specs.

## Setup

1. Push this repo to a public GitHub repo. If it is not `e-minguez/t3code-obs`, change the URL in
   `obs/*.service` and `obs/project.xml`.
2. Create the OBS project (default `home:<user>:t3code`): `./obs/setup.sh`
3. Create a token that can only run source services:
   `osc -A https://api.opensuse.org token --create --operation runservice`
4. In the GitHub repo add secret `OBS_TOKEN` and variable `OBS_PROJECT`
   (e.g. `home:eminguez:t3code`).

## Test locally

Needs podman. Builds, lints, installs and starts the app in a container:

```sh
./test-build.sh leap:16.1 t3code
./test-build.sh tumbleweed t3code-nightly
```

Downloads and RPMs are kept in `~/.cache/t3code-obs`.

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
sudo zypper in t3code-cli        # t3 command and headless server, no desktop app
```

## Headless server (t3code-cli)

Runs agents on this machine for the T3 Code app on other devices, through T3 Connect:

```sh
t3 connect link                              # sign in, use the same account on the other device
systemctl --user enable --now t3-server
loginctl enable-linger                       # keep running after logout, start at boot
t3 connect status
```

- After `zypper up`, run `systemctl --user restart t3-server`. Updates do not restart it because
  that would interrupt running agents.
- Do not use `t3 up`, `t3 service install` or `t3 update`. They download a separate copy into
  `~/.t3` and `~/.local/bin` that zypper does not update.
- Do not run the desktop app on the same machine at the same time, both use `~/.t3`.
- T3 Connect needs `cloudflared`. `t3-server` uses the openSUSE package if this T3 Code release
  accepts its version. Otherwise T3 Code downloads its own copy into `~/.t3/tools`.
- Settings such as `T3CODE_PORT` go in `~/.t3/service.env`. Logs are in `~/.t3/userdata/logs`.

## Differences from the upstream .deb

- `libffmpeg.so` is replaced with Electron's own build without H.264/AAC, which OBS does not
  allow. H.264/AAC media does not play inside the app.
- The built-in updater is off. Updates come from zypper.
- `chrome-sandbox` is not setuid. The sandbox uses unprivileged user namespaces.
- Installed in `/usr/lib64/<package>` instead of `/opt`.

## How it works

1. `.github/workflows/update.yml` runs daily. `generate.sh` reads the latest upstream releases
   and renders `template/*.spec.in` into `t3code/`, `t3code-nightly/` and `t3code-cli/`.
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

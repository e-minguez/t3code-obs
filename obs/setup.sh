#!/usr/bin/env bash
# Create or update the OBS project and its packages. Needs a configured osc.
# The GitHub repo in obs/*.service has to be public and pushed first.
# Set OSC to use another osc command, e.g. a container wrapper.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

read -ra osc <<<"${OSC:-osc} -A https://api.opensuse.org"
user="${OBS_USER:-$("${osc[@]}" whois | cut -d: -f1)}"
project="${OBS_PROJECT:-home:$user:t3code}"
echo "Project: $project"

# put <API path> <content>
put() { "${osc[@]}" api -X PUT -d "$2" "$1" >/dev/null; }

put "/source/$project/_meta" \
  "$(sed -e "s|@PROJECT@|$project|" -e "s|@USER@|$user|" project.xml)"

for package in t3code t3code-nightly t3code-cli; do
  put "/source/$project/$package/_meta" "<package name=\"$package\" project=\"$project\">
  <title>$package</title>
  <description>Desktop GUI for local coding agents</description>
  <url>https://github.com/pingdotgg/t3code</url>
</package>"
  put "/source/$project/$package/_constraints" "$(<_constraints)"
  put "/source/$project/$package/_service" "$(<"$package.service")"
  echo "Configured $package"
done

echo "Status: https://build.opensuse.org/project/show/$project"

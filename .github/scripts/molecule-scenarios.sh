#!/usr/bin/env bash
# Usage: molecule-scenarios.sh <event> [base-sha]; prints the {scenario, distro} pairs to run as a JSON list.
set -euo pipefail

event=${1:?usage: molecule-scenarios.sh <event> [base-sha]}
base=${2:-}
dir=extensions/molecule
namespace=$(awk '/^namespace:/ {print $2}' galaxy.yml)
name=$(awk '/^name:/ {print $2}' galaxy.yml)
# cluster exercises the OS-facing install on every distro; ha, update and uninstall only on this one.
single_distro=debian13

# Captured first: a failure inside a process substitution would not stop the script under set -e.
scenarios=$(find "$dir" -mindepth 2 -maxdepth 2 -name molecule.yml -printf '%h\n' | xargs -n1 basename | sort)
distro_names=$(awk '/molecule_distro:/ {print $2}' "$dir/inventory/hosts.yml" | sort -u)
mapfile -t all <<< "$scenarios"
mapfile -t distros <<< "$distro_names"

pairs() {
  for s in "$@"; do
    if [[ $s == cluster ]]; then
      for d in "${distros[@]}"; do jq -cn --arg s "$s" --arg d "$d" '{scenario: $s, distro: $d}'; done
    else
      jq -cn --arg s "$s" --arg d "$single_distro" '{scenario: $s, distro: $d}'
    fi
  done | jq -cs .
}

if [[ $event != pull_request ]]; then
  pairs "${all[@]}"
  exit 0
fi

[[ -n $base ]] || { echo 'pull_request needs a base sha' >&2; exit 1; }
diff=$(git diff --name-only "$base"...HEAD)
mapfile -t changed <<< "$diff"

for f in "${changed[@]}"; do
  if [[ $f =~ ^($dir/(config\.yml|inventory/|utils/|requirements\.)|requirements\.(txt|yml)$|galaxy\.yml$|\.github/(workflows/ci\.yml|scripts/molecule-)) ]]; then
    pairs "${all[@]}"
    exit 0
  fi
done

# A scenario depends on the roles its playbooks name and, through the bundled playbook, on every
# role and file under playbooks/.
selected=()
for s in "${all[@]}"; do
  files=("$dir/$s"/*.yml)
  for f in "${changed[@]}"; do
    if [[ $f == "$dir/$s/"* ]]; then
      selected+=("$s"); break
    fi
    if [[ $f =~ ^(roles|playbooks)/ ]] && grep -qs 'playbooks/playbook\.yml' "${files[@]}"; then
      selected+=("$s"); break
    fi
    if [[ $f =~ ^roles/([^/]+)/ ]] && grep -qsE "$namespace\.$name\.${BASH_REMATCH[1]}([^[:alnum:]_]|\$)" "${files[@]}"; then
      selected+=("$s"); break
    fi
  done
done

pairs "${selected[@]+"${selected[@]}"}"

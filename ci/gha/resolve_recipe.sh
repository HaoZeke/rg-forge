#!/usr/bin/env bash
# Resolve a package directory to a rattler-build --recipe path.
# Local recipes keep recipe.yaml in-tree. External recipes use recipe.pin:
#   repo=<git url>
#   commit=<full sha>
#   path=<path inside that commit>
# and are checked out in the build scratch directory.
set -euo pipefail

pkg=${1:?package directory is required}
root=$(cd "$(dirname "$0")/../.." && pwd)
pkg_dir=$pkg
if [[ "$pkg_dir" != /* ]]; then
  pkg_dir="$root/$pkg"
fi
if [[ ! -d "$pkg_dir" ]]; then
  echo "resolve_recipe: missing package directory: $pkg_dir" >&2
  exit 1
fi

if [[ -f "$pkg_dir/recipe.yaml" ]]; then
  printf '%s\n' "$pkg_dir"
  exit 0
fi

pin="$pkg_dir/recipe.pin"
if [[ ! -f "$pin" ]]; then
  echo "resolve_recipe: $pkg_dir has neither recipe.yaml nor recipe.pin" >&2
  exit 1
fi

repo=
commit=
path=
while IFS= read -r line || [[ -n "$line" ]]; do
  case "$line" in
    '' | \#*) continue ;;
    repo=*) repo=${line#repo=} ;;
    commit=*) commit=${line#commit=} ;;
    path=*) path=${line#path=} ;;
    *)
      echo "resolve_recipe: unknown pin key in $pin: $line" >&2
      exit 1
      ;;
  esac
done <"$pin"

if [[ -z "$repo" || -z "$commit" || -z "$path" ]]; then
  echo "resolve_recipe: $pin must set repo, commit and path" >&2
  exit 1
fi
if [[ ! "$commit" =~ ^[0-9a-f]{40}$ ]]; then
  echo "resolve_recipe: commit must be a full 40-char sha1: $commit" >&2
  exit 1
fi

if [[ "$repo" != https://* || "$path" == /* || "/$path/" == */../* ]]; then
  echo "Invalid external recipe repository or path in $pin" >&2
  exit 1
fi
scratch=${2:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}}
checkout=$(mktemp -d "$scratch/rg-forge-recipe.XXXXXXXX")
git -C "$checkout" init --quiet
git -C "$checkout" fetch --quiet --depth 1 --filter=blob:none "$repo" "$commit"
[[ $(git -C "$checkout" rev-parse FETCH_HEAD) == "$commit" ]]
git -C "$checkout" sparse-checkout set "$path"
git -C "$checkout" checkout --quiet --detach FETCH_HEAD
[[ -f "$checkout/$path/recipe.yaml" ]]
printf '%s\n' "$checkout/$path"

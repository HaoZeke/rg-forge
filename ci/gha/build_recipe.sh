#!/usr/bin/env bash
# A recipe may write an archive before its installed-package tests finish.
# Each build sees only the archives accepted by preceding recipes.
# External packages keep recipe.pin + variants.yaml in-tree; resolve_recipe.sh
# checks out the pinned recipe tree for rattler-build.
set -euo pipefail
pkg=${1:?package directory is required}
target=${2:?target platform is required}
here=$(cd "$(dirname "$0")" && pwd)
variants=$pkg
if [[ "$variants" != /* ]]; then
  variants="$(cd "$here/../.." && pwd)/$pkg"
fi
if [[ ! -f "$variants/variants.yaml" ]]; then
  echo "build_recipe: missing $variants/variants.yaml" >&2
  exit 1
fi
qualified="${RUNNER_TEMP:-$PWD/output}/rg-forge-qualified"
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/rg-forge-build.XXXXXXXX")
recipe=$("$here/resolve_recipe.sh" "$pkg" "$work")
shopt -s nullglob

for platform in "$target" noarch; do
  mkdir -p "$work/$platform" "$qualified/$platform"
  for archive in "$qualified/$platform/"*.conda "$qualified/$platform/"*.tar.bz2; do
    cp "$archive" "$work/$platform/"
  done
done

python -m conda_index --subdir "$target" --subdir noarch "$work"

USE_SCCACHE=1 rattler-build build --experimental \
  -m conda_build_config.yaml -m "$variants/variants.yaml" --no-build-id \
  --recipe "$recipe" --target-platform "$target" --output-dir "$work"

for platform in "$target" noarch; do
  for archive in "$work/$platform/"*.conda "$work/$platform/"*.tar.bz2; do
    if [[ ! -f "$qualified/$platform/${archive##*/}" ]]; then
      mv "$archive" "$qualified/$platform/"
    fi
  done
done

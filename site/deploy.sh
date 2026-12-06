#!/usr/bin/env bash
# Copies a built site into the checked-out gh-pages branch, replacing one
# version of the docs and leaving the others alone.
#
#   deploy.sh <build dir> <gh-pages checkout> [version dir]
#
# With no version dir the build is the latest release, which lives at the root
# next to the other versions' directories, so those are kept.
set -euo pipefail

build="$1"
pages="$2"
dir="${3:-}"

if [ -z "$dir" ]; then
  # Clear the root, except git's data, GitHub Pages' own files and the
  # directories that belong to other versions.
  find "$pages" -mindepth 1 -maxdepth 1 \
    ! -name .git ! -name .nojekyll ! -name CNAME ! -name next ! -name v1 \
    -exec rm -rf {} +
  target="$pages"
else
  rm -rf "${pages:?}/$dir"
  mkdir -p "$pages/$dir"
  target="$pages/$dir"
fi

cp -a "$build/." "$target/"

# GitHub Pages skips files that start with an underscore unless this exists.
touch "$pages/.nojekyll"

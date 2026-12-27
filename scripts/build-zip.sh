#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
version=$(sed -n 's/^  version = "\(.*\)",$/\1/p' manifest.lua)
# Kirizuku takes the release's tag for the version.
if [[ "${GITHUB_REF_TYPE:-}" == tag && "${GITHUB_REF_NAME:-}" != "v${version}" ]]; then
  echo "the tag is ${GITHUB_REF_NAME:-unknown}, and manifest.lua has version ${version}" >&2
  exit 1
fi
rm -rf dist
mkdir -p dist
zip -X -q -r dist/fxckmiui-screenshot.kiri manifest.lua init.lua src -i "*.lua"
unzip -l dist/fxckmiui-screenshot.kiri

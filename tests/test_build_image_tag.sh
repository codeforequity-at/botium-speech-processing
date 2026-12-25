#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../.buildkite/scripts/build-image.sh
source "${repo_root}/.buildkite/scripts/build-image.sh"

assert_eq() {
  local actual="$1"
  local expected="$2"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "Expected '${expected}', got '${actual}'" >&2
    exit 1
  fi
}

assert_eq "$(release_image_tag "release/26.12.1-rc01")" "26.12.1-rc01"
assert_eq "$(release_image_tag "26.12.1")" "26.12.1"
validate_image_tag "26.12.1-rc01"
validate_image_tag "develop-20261216-1628-42"

if (validate_image_tag "release/26.12.1") 2>/dev/null; then
  echo "A tag containing / must be rejected" >&2
  exit 1
fi

tag="$(develop_image_tag 42)"
[[ "${tag}" =~ ^develop-[0-9]{8}-[0-9]{4}-42$ ]] || {
  echo "Unexpected develop tag '${tag}'" >&2
  exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}/missing-makefile" "${tmp}/root-makefile"
touch "${tmp}/root-makefile/Makefile"
if (build_directory "${tmp}/missing-makefile") 2>/dev/null; then
  echo "A directory without a Makefile must be rejected" >&2
  exit 1
fi
assert_eq "$(build_directory "${tmp}/root-makefile")" "${tmp}/root-makefile"
assert_eq "$(build_directory "${repo_root}")" "${repo_root}"

pipeline="${repo_root}/.buildkite/pipeline.yml"
grep -Fq 'queue: "botium-development"' "${pipeline}"
grep -Fq 'docker#v5.13.0' "${pipeline}"
grep -Fq '/var/run/docker.sock:/var/run/docker.sock' "${pipeline}"
grep -Fq '.buildkite/scripts/build-image.sh develop' "${pipeline}"
grep -Fq '.buildkite/scripts/build-image.sh release' "${pipeline}"
if grep -Eq 'ecs |update-service|trigger:' "${pipeline}"; then
  echo "Pipeline must only build images" >&2
  exit 1
fi

bash -n "${repo_root}/.buildkite/scripts/build-image.sh"
echo "Buildkite image tag tests passed."

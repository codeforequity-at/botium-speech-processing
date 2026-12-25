#!/usr/bin/env bash
# Build and push botium.speech from the commit Buildkite already checked out.
# develop: tag develop-YYYYMMDD-HHMM-<build number>, Makefile target develop
# release: tag is the release/<suffix> branch suffix, Makefile target release
set -euo pipefail

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

require_env() {
  local name="$1"
  if [[ -z "${!name:-}" ]]; then
    echo "Missing required environment variable: ${name}" >&2
    exit 1
  fi
}

validate_image_tag() {
  local tag="$1"
  if [[ ! "${tag}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]]; then
    echo "Invalid Docker image tag '${tag}'. Use letters, digits, underscores, dots, and dashes; do not include '/'." >&2
    exit 1
  fi
}

release_image_tag() {
  local branch="$1"
  if [[ "${branch}" == release/* ]]; then
    printf '%s\n' "${branch#release/}"
  else
    printf '%s\n' "${branch}"
  fi
}

develop_image_tag() {
  local build_number="${1:-local}"
  printf 'develop-%s-%s\n' "$(date +%Y%m%d-%H%M)" "${build_number}"
}

repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd
}

build_directory() {
  local root="$1"
  if [[ -f "${root}/Makefile" ]]; then
    printf '%s\n' "${root}"
  else
    echo "No Makefile in ${root}" >&2
    return 1
  fi
}

set_image_tag_metadata() {
  if command -v buildkite-agent >/dev/null 2>&1 && [[ -n "${BUILDKITE_BUILD_ID:-}" ]]; then
    buildkite-agent meta-data set "image-tag" "${IMAGE_TAG}" || true
    buildkite-agent meta-data set "ci-branch" "${CI_BRANCH}" || true
  fi
}

build_and_push() {
  local mode="$1"
  local root build_dir
  root="$(repo_root)"
  build_dir="$(build_directory "${root}")"

  require_command aws
  require_command docker
  require_command make
  require_env AWS_REGISTRY_HOSTNAME
  require_env AWS_REGISTRY_REGION

  echo "Logging in to ECR registry ${AWS_REGISTRY_HOSTNAME}..."
  aws ecr get-login-password --region "${AWS_REGISTRY_REGION}" \
    | docker login --username AWS --password-stdin "${AWS_REGISTRY_HOSTNAME}"

  echo "Building ${mode} image ${IMAGE_TAG} from ${build_dir} (branch ${CI_BRANCH})..."
  make -C "${build_dir}" "${mode}" \
    SPEECH_VERSION="${IMAGE_TAG}" \
    AWS_REGISTRY_HOSTNAME="${AWS_REGISTRY_HOSTNAME}"
  echo "Pushed ${AWS_REGISTRY_HOSTNAME}/botium.speech:${IMAGE_TAG}"
}

main() {
  local mode="${1:-}"
  case "${mode}" in
    develop|release) ;;
    *)
      echo "Usage: $0 develop|release" >&2
      exit 1
      ;;
  esac

  CI_BRANCH="${CI_BRANCH:-${BUILDKITE_BRANCH:-}}"
  if [[ -z "${CI_BRANCH}" ]]; then
    echo "Missing branch. Set CI_BRANCH or BUILDKITE_BRANCH." >&2
    exit 1
  fi

  if [[ -n "${SPEECH_VERSION:-${IMAGE_TAG:-}}" ]]; then
    IMAGE_TAG="${SPEECH_VERSION:-${IMAGE_TAG}}"
  elif [[ "${mode}" == "develop" ]]; then
    IMAGE_TAG="$(develop_image_tag "${BUILDKITE_BUILD_NUMBER:-${BUILD_NUMBER:-local}}")"
  else
    IMAGE_TAG="$(release_image_tag "${CI_BRANCH}")"
  fi
  validate_image_tag "${IMAGE_TAG}"

  export IMAGE_TAG CI_BRANCH
  echo "Image tag: ${IMAGE_TAG}"
  echo "Branch: ${CI_BRANCH}"
  set_image_tag_metadata
  build_and_push "${mode}"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi

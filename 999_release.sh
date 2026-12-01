#!/usr/bin/env bash
# Publishes a new version of the LLASER workshop app: the images that attendees download.
# Checks that main is pushed and green, tags it with the next version, pushes the tag,
# waits for the image build, and checks that the "1" images now point to the new version.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_PREFIX="ghcr.io/pxl-research/llaser-workshop-demo"
IMAGES=(backend frontend)
# The tag that docker-compose.yml pulls by default (LLASER_TAG).
ATTENDEE_TAG="1"

DRY_RUN=0
VERSION=""

usage() {
  cat <<'EOF'
Usage: ./999_release.sh [--dry-run] [vX.Y.Z]

Publishes the current main as a new version: attendees get it at their next
./001_start_llaser.sh. Without vX.Y.Z, the patch number of the newest tag goes up
by one (v1.0.11 -> v1.0.12).

Before tagging, it checks that you are on main, that main is committed and pushed,
and that the CI on main passed. It asks before it pushes anything.

Options:
  --dry-run  Run all checks and show the version, but do not tag or push.
EOF
}

fail() {
  echo "Stopped: $*" >&2
  exit 1
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run)
        DRY_RUN=1
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      v[0-9]*.[0-9]*.[0-9]*)
        VERSION="$1"
        ;;
      *)
        echo "Unknown option: $1"
        usage
        exit 1
        ;;
    esac
    shift
  done
}

check_tools() {
  local tool
  for tool in git gh docker; do
    command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed."
  done
  gh auth status >/dev/null 2>&1 || fail "gh is not logged in. Run: gh auth login"
}

check_main_is_pushed() {
  local branch
  branch="$(git rev-parse --abbrev-ref HEAD)"
  [[ "$branch" == "main" ]] || fail "you are on '$branch'. Switch to main first."

  if ! git diff --quiet || ! git diff --cached --quiet; then
    git status --short
    fail "main has uncommitted changes. Commit and push them, or stash them."
  fi
  if [[ -n "$(git ls-files --others --exclude-standard)" ]]; then
    echo "Note: there are untracked files. They are not part of the release:"
    git ls-files --others --exclude-standard | sed 's/^/  /'
  fi

  git fetch --quiet origin main --tags
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] ||
    fail "your main differs from origin/main. Run git pull and git push first."
}

# Prints the conclusion of the ci run for this commit on main: success, failure, ... or "running".
ci_result_for() {
  local commit="$1"
  gh run list --workflow ci --branch main --commit "$commit" --limit 1 \
    --json status,conclusion --jq '.[0] | if . == null then "missing" elif .status != "completed" then "running" else .conclusion end'
}

check_ci_passed() {
  local commit result
  commit="$(git rev-parse HEAD)"
  result="$(ci_result_for "$commit")"

  if [[ "$result" == "running" ]]; then
    echo "The CI on main is still running for this commit. Waiting for it..."
    gh run watch "$(gh run list --workflow ci --branch main --commit "$commit" --limit 1 --json databaseId --jq '.[0].databaseId')" \
      --interval 20 >/dev/null || true
    result="$(ci_result_for "$commit")"
  fi

  case "$result" in
    success) echo "CI on main: passed." ;;
    missing) fail "no CI run found for this commit on main. Was it pushed?" ;;
    *) fail "the CI on main did not pass ($result). Fix it first: gh run list --workflow ci --branch main" ;;
  esac
}

newest_tag() {
  git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -1
}

# v1.0.11 -> v1.0.12
next_patch_version() {
  local major minor patch
  IFS=. read -r major minor patch <<<"${1#v}"
  echo "v${major}.${minor}.$((patch + 1))"
}

choose_version() {
  local previous="$1"
  if [[ -z "$VERSION" ]]; then
    [[ -n "$previous" ]] || fail "there is no version tag yet. Give one, e.g. ./999_release.sh v1.0.0"
    VERSION="$(next_patch_version "$previous")"
  fi
  if git rev-parse --quiet --verify "refs/tags/$VERSION" >/dev/null; then
    fail "$VERSION already exists. Give a newer version."
  fi
}

show_release_and_confirm() {
  local previous="$1"
  local already_tagged
  already_tagged="$(git tag --points-at HEAD --list 'v*' | head -1)"

  echo
  echo "New version: $VERSION (previous: ${previous:-none})"
  if [[ -n "$already_tagged" ]]; then
    echo "Note: this commit is already tagged $already_tagged; a new tag builds the same code again."
  elif [[ -n "$previous" ]]; then
    echo "Commits since $previous:"
    git log --oneline "$previous"..HEAD | sed 's/^/  /'
  fi
  echo

  if [[ "$DRY_RUN" == 1 ]]; then
    echo "Dry run: nothing was tagged or pushed."
    exit 0
  fi

  local answer
  read -r -p "Tag and push $VERSION? Attendees get it at their next start. [y/N] " answer
  [[ "$answer" == "y" || "$answer" == "Y" ]] || fail "nothing was tagged."
}

tag_and_push() {
  git tag -a "$VERSION" -m "Release $VERSION"
  git push origin "$VERSION"
}

# The run for a new tag shows up a few seconds after the push.
find_tag_run() {
  local run_id
  for _ in $(seq 30); do
    run_id="$(gh run list --workflow ci --branch "$VERSION" --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
    if [[ -n "$run_id" ]]; then
      echo "$run_id"
      return 0
    fi
    sleep 2
  done
  return 1
}

wait_for_image_build() {
  local run_id
  run_id="$(find_tag_run)" || fail "no CI run started for $VERSION. Check: gh run list --workflow ci"
  echo "Building the images for $VERSION (about 10 minutes): $(gh run view "$run_id" --json url --jq .url)"
  gh run watch "$run_id" --interval 30 --exit-status >/dev/null ||
    fail "the image build for $VERSION failed. Attendees still get the previous version. See: gh run view $run_id"
}

image_digest() {
  docker buildx imagetools inspect "$1" --format '{{.Manifest.Digest}}' 2>/dev/null
}

check_attendee_images() {
  local image published attendee all_ok=1
  for image in "${IMAGES[@]}"; do
    published="$(image_digest "$IMAGE_PREFIX/$image:${VERSION#v}")"
    attendee="$(image_digest "$IMAGE_PREFIX/$image:$ATTENDEE_TAG")"
    if [[ -n "$published" && "$published" == "$attendee" ]]; then
      echo "  $image:$ATTENDEE_TAG = $image:${VERSION#v}"
    else
      echo "  $image:$ATTENDEE_TAG does NOT point to $image:${VERSION#v} yet"
      all_ok=0
    fi
  done
  [[ "$all_ok" == 1 ]] || fail "the attendee images were not updated. Check the CI run."
}

main() {
  parse_args "$@"
  cd "$ROOT_DIR"

  check_tools
  check_main_is_pushed
  check_ci_passed

  local previous
  previous="$(newest_tag)"
  choose_version "$previous"
  show_release_and_confirm "$previous"

  tag_and_push
  wait_for_image_build
  echo "Checking the images that attendees download:"
  check_attendee_images
  echo "Done: attendees get $VERSION at their next ./001_start_llaser.sh."
}

main "$@"

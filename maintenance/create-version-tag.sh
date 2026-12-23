#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: $0 [repository-path] [options]

Performs the same steps as the GitHub Actions "Create version tag" workflow locally.

Arguments:
  [repository-path]   Path to the local git repository
                      (default: current directory)

Options:
  -p, --repo PATH           Explicitly set repository path
                            (overrides positional argument)
  -b, --branch BRANCH       Branch to use for tag generation (default: master)
  -d, --description TEXT    Description / message for the annotated tag (default: empty)
  -t, --trailing TEXT       Text appended to the version tag (default: empty)
  -s, --sign                Sign the annotated tag with your configured signing key
  -r, --remote REMOTE       Name of the remote to push the tag to.
                            If omitted, the tag is created locally only (no push).
  -n, --dry-run             Compute and show the tag, but do not create or push it
  -h, --help                Show this help

Examples:
  # Use current directory (create tag locally only)
  $0
  $0 .
  $0 -p .

  # Create a signed tag and push it to a remote
  $0 -s -r origin
  $0 -p /path/to/libbitcoin-server -b master -d "Release notes" -t "-rc1" -s -r origin
EOF
}

# Defaults matching the workflow
BRANCH="master"
DESCRIPTION=""
SUFFIX=""
DRY_RUN=0
SIGN_TAG=0
REPO=""
REMOTE=""

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--repo)
      REPO="${2:-}"
      shift 2
      ;;
    -b|--branch)
      BRANCH="${2:-}"
      shift 2
      ;;
    -d|--description)
      DESCRIPTION="${2:-}"
      shift 2
      ;;
    -t|--trailing)
      SUFFIX="${2:-}"
      shift 2
      ;;
    -s|--sign)
      SIGN_TAG=1
      shift
      ;;
    -r|--remote)
      REMOTE="${2:-}"
      shift 2
      ;;
    -n|--dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [[ -z "${REPO}" ]]; then
        REPO="$1"
      else
        echo "Unexpected argument: $1" >&2
        usage >&2
        exit 1
      fi
      shift
      ;;
  esac
done

# Default to current directory if nothing was provided
if [[ -z "${REPO}" ]]; then
  REPO="."
fi

# Resolve to absolute path for clearer messages
REPO="$(cd "${REPO}" && pwd)"

if [[ ! -d "${REPO}" ]]; then
  echo "Error: directory does not exist: ${REPO}" >&2
  exit 1
fi

cd "${REPO}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Error: not a git repository: ${REPO}" >&2
  exit 1
fi

echo "Using repository: ${REPO}"

# ------------------------------------------------------------------
# Step 1: Checkout equivalent (switch to the requested branch)
# ------------------------------------------------------------------
echo "=== Checking out branch: ${BRANCH} ==="
git fetch ${REMOTE} --tags 2>/dev/null || true
git checkout "${BRANCH}"
# Do NOT pull – we want to stay on the staged / checked-out commit

# ------------------------------------------------------------------
# Step 2: Compute version
# ------------------------------------------------------------------
echo "=== Computing version ==="

CMAKE_FILE="builds/cmake/CMakeLists.txt"
if [[ ! -f "${CMAKE_FILE}" ]]; then
  echo "Error: ${CMAKE_FILE} not found." >&2
  exit 1
fi

MAJOR=$(grep -oP 'set\(\s*LIBBITCOIN_VERSION_MAJOR\s+\K[0-9]+' "${CMAKE_FILE}")
MINOR=$(grep -oP 'set\(\s*LIBBITCOIN_VERSION_MINOR\s+\K[0-9]+' "${CMAKE_FILE}")
PATCH=$(git rev-list --count HEAD)

if [[ -z "${MAJOR}" || -z "${MINOR}" ]]; then
  echo "Error: could not extract MAJOR/MINOR from ${CMAKE_FILE}" >&2
  exit 1
fi

TAG="v${MAJOR}.${MINOR}.${PATCH}${SUFFIX}"

echo "major=${MAJOR}"
echo "minor=${MINOR}"
echo "patch=${PATCH}"
echo "tag=${TAG}"
echo "Computed tag: ${TAG}"

# ------------------------------------------------------------------
# Step 3: Create tag
# ------------------------------------------------------------------
echo "=== Creating tag ==="

TAG_EXISTS_LOCALLY=0
if git rev-parse "${TAG}" >/dev/null 2>&1; then
  echo "Tag ${TAG} already exists locally."
  TAG_EXISTS_LOCALLY=1
fi

if [[ ${DRY_RUN} -eq 1 ]]; then
  if [[ ${TAG_EXISTS_LOCALLY} -eq 0 ]]; then
    if [[ ${SIGN_TAG} -eq 1 ]]; then
      echo "[dry-run] Would create signed annotated tag: ${TAG}"
    else
      echo "[dry-run] Would create annotated tag: ${TAG}"
    fi
    echo "[dry-run] Message: ${DESCRIPTION}"
  else
    echo "[dry-run] Tag ${TAG} already exists locally; would skip creation."
  fi
  if [[ -n "${REMOTE}" ]]; then
    if git ls-remote --exit-code --tags "${REMOTE}" "refs/tags/${TAG}" >/dev/null 2>&1; then
      echo "[dry-run] Tag ${TAG} already exists on remote '${REMOTE}'; would skip push."
    else
      echo "[dry-run] Would push: git push ${REMOTE} ${TAG}"
    fi
  else
    echo "[dry-run] Would not push (no remote specified)"
  fi
  exit 0
fi

if [[ ${TAG_EXISTS_LOCALLY} -eq 0 ]]; then
  if [[ ${SIGN_TAG} -eq 1 ]]; then
    git tag -s "${TAG}" -m "${DESCRIPTION}"
    echo "Created signed annotated tag '${TAG}' locally."
  else
    git tag -a "${TAG}" -m "${DESCRIPTION}"
    echo "Created annotated tag '${TAG}' locally."
  fi
else
  echo "Skipping local tag creation (already exists)."
fi

if [[ -n "${REMOTE}" ]]; then
  if git ls-remote --exit-code --tags "${REMOTE}" "refs/tags/${TAG}" >/dev/null 2>&1; then
    echo "Tag '${TAG}' already exists on remote '${REMOTE}'; skipping push."
  else
    git push "${REMOTE}" "${TAG}"
    echo "Pushed tag '${TAG}' to remote '${REMOTE}'."
  fi
else
  echo "No remote specified; tag remains local only."
fi

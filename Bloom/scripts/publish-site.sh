#!/bin/zsh
# Publishes Vesper's website: puts the committed site/ folder on the gh-pages branch, which GitHub
# Pages serves at https://rajwardhandeshmukh-real.github.io/vesper/. Run it after committing a change
# to site/. Each run adds one commit to gh-pages (no force pushes).
set -euo pipefail
REPO="${0:A:h:h:h}"
cd "$REPO"

[[ -z "$(git status --porcelain -- site)" ]] || { echo "✗ Commit your changes to site/ first"; exit 1; }
command -v gh >/dev/null && gh auth status >/dev/null 2>&1 || { echo "✗ Sign in to the GitHub CLI first: gh auth login"; exit 1; }
# git itself may sign in as another GitHub account saved on this Mac: use gh's account.
GIT_GH=(git -c credential.helper= -c 'credential.helper=!gh auth git-credential')

TREE=$(git rev-parse "HEAD:site")
PARENT=()
if "${GIT_GH[@]}" ls-remote --exit-code origin refs/heads/gh-pages >/dev/null 2>&1; then
  "${GIT_GH[@]}" fetch -q origin gh-pages
  if [[ "$(git rev-parse "FETCH_HEAD^{tree}")" == "$TREE" ]]; then
    echo "✓ The website is already up to date"; exit 0
  fi
  PARENT=(-p FETCH_HEAD)
fi
COMMIT=$(git commit-tree "$TREE" "${PARENT[@]}" -m "Website from $(git rev-parse --short HEAD)")
"${GIT_GH[@]}" push -q origin "${COMMIT}:refs/heads/gh-pages"
echo "✓ Published the website from $(git rev-parse --short HEAD); live in a minute or two at"
echo "  https://rajwardhandeshmukh-real.github.io/vesper/"

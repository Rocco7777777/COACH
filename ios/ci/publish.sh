#!/bin/bash
# Puts a folder on a branch of its own, in place of what was there. usage: TOKEN=... bash ci/publish.sh folder branch
set -e
[ -d "$1" ] || exit 0
T=$(mktemp -d)
cp -R "$1/." "$T"
cd "$T"
git init -q -b "$2"
git config user.name "github-actions"
git config user.email "github-actions@users.noreply.github.com"
git add -A
git commit -qm "$2 $GITHUB_SHA"
git push -qf "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "$2"
rm -rf "$T"

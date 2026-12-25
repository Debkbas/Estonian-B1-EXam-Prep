#!/bin/bash
# Replaces a branch with the commit in the current folder. One refused upload
# must not cost a whole build, so it tries again: push.sh <branch>
for wait in 0 10 30 60 120; do
  sleep "$wait"
  git push -qf "https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" "$1" && exit 0
  echo "Upload to $1 failed."
done
exit 1

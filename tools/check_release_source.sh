#!/bin/bash
set -euo pipefail

[[ "$GITHUB_REF" == refs/heads/main && "$SOURCE_SHA" == "$GITHUB_SHA" ]]
[[ "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(git rev-parse HEAD)" == "$SOURCE_SHA" ]]
[[ "$(gh api "repos/$GITHUB_REPOSITORY/commits/main" --jq .sha)" == "$SOURCE_SHA" ]]
[[ "$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yml --branch main \
    --event push --commit "$SOURCE_SHA" --limit 1 --json conclusion --jq '.[0].conclusion')" == success ]]
existing_tag=$(git ls-remote --tags origin "refs/tags/$VERSION")
[[ -z "$existing_tag" ]]

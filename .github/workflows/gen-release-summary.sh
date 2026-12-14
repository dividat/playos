#!/bin/bash
set -euo pipefail

RELEASE_TAG="$1"

# Find the previous "proper" release (i.e. not VALIDATION) tag.
# Note: `--version-sort` incorrectly sorts semver pre-releases, but
# these get filtered out later, so it does not matter.
prev_tag="$(git tag \
    | sort --version-sort \
    | grep -B10000 "$RELEASE_TAG" \
    | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
    | head -n -1 \
    | tail -1)" || echo ""

if [[ -z "$prev_tag" ]]; then
    echo "Error: failed to determine previous release tag, are you sure input tag $RELEASE_TAG exists?"
    exit 1
else
    echo "Previous proper release tag is: $prev_tag" >&2
fi

TEST_DISK_HASH=$(nix hash file "$(readlink ./result/playos-release-disk-$RELEASE_TAG.img.zst)")

echo -e "
# Release $RELEASE_TAG

## Artifacts

- Test disk: [https://playos-test-disks.dividump.xyz/by-tag/playos-release-disk-$RELEASE_TAG.img.zst](https://playos-test-disks.dividump.xyz/by-tag/playos-release-disk-$RELEASE_TAG.img.zst)
- Test disk hash: \`$TEST_DISK_HASH\`

## Changelog

"

# print changelog since $prev_tag (exclusive)
grep -E -B10000 "^# \[$prev_tag\]" ./Changelog.md \
    | head -n -1 \
    | sed -E 's/#+/\0##/'

#!/bin/sh
# Migration 0.3.0 -> 0.4.0, step approve-contract-baseline.
#
# Writes the review marker .megabrain/reviewed.json [G-6] from the contract
# layer as committed at HEAD. Up to 0.3.0 the contract layer could only be
# committed with the user's approval [G-3], so HEAD is by construction the
# approved state. The working tree is deliberately not used: earlier packs in
# the chain may already have edited AGENTS.md, and those edits must show up
# as pending review rather than be approved silently.
#
# Runs the release's own checker, which ships next to this pack in the
# release tarball; the instance's checker does not know the marker yet.
# Idempotent: an existing marker is left untouched.
#
# Run from the instance root.

set -eu

if [ ! -f megabrain.md ]; then
    echo "approve-contract-baseline: no megabrain.md here; run this from the instance root" >&2
    exit 1
fi

if [ -f .megabrain/reviewed.json ]; then
    echo "approve-contract-baseline: .megabrain/reviewed.json already exists, nothing to do"
    exit 0
fi

pack_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
checker="$pack_dir/../../template/scripts/megabrain.py"
if [ ! -f "$checker" ]; then
    echo "approve-contract-baseline: the release checker was not found at $checker" >&2
    exit 1
fi

if ! git rev-parse -q --verify HEAD >/dev/null; then
    echo "approve-contract-baseline: the instance has no commits; nothing can have been approved" >&2
    exit 1
fi

python3 "$checker" review approve --root . --from-head

if ! grep -q '"files"' .megabrain/reviewed.json; then
    echo "approve-contract-baseline: the marker was not written correctly" >&2
    exit 1
fi

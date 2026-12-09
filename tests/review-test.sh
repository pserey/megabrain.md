#!/bin/sh
# Exercises the contract review marker [G-3] on a freshly installed instance.
# Not shipped: tests live outside template/.
#
#   sh tests/review-test.sh

set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

failures=0
pass() { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; failures=$((failures + 1)); }
check() {
    desc=$1; shift
    if "$@" >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}

GIT_CONFIG_NOSYSTEM=1
HOME="$work/home"
mkdir -p "$HOME"
# Pin the global config inside the sandbox: with XDG_CONFIG_HOME set, git
# would otherwise write --global settings to the real ~/.config/git/config.
XDG_CONFIG_HOME="$HOME/.config"
GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
export GIT_CONFIG_NOSYSTEM HOME XDG_CONFIG_HOME GIT_CONFIG_GLOBAL
git config --global user.name tester
git config --global user.email tester@example.invalid
git config --global init.defaultBranch main

bash "$repo_root/tools/build-release.sh" "$work/dist" >/dev/null
bash "$repo_root/install.sh" --tarball "$work/dist/megabrain-template.tar.gz" --dir "$work/brain" >/dev/null

I="$work/brain"
mb() { python3 "$I/scripts/megabrain.py" "$@"; }
status() { mb review status --root "$I"; }
doctor_warns() { python3 "$I/scripts/megabrain.py" doctor --root "$I" --spec-version 0.4.0 --only contract-review | grep -q "$1"; }

check "the installer writes the review marker" test -f "$I/.megabrain/reviewed.json"
check "  ...and commits it" git -C "$I" ls-files --error-unmatch .megabrain/reviewed.json
check "a fresh install has nothing pending" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q '^clean'"
check "doctor passes review-marker" mb doctor --root "$I" --spec-version 0.4.0 --only review-marker
check "the marker covers AGENTS.md and core procedures" sh -c "
    grep -q '\"AGENTS.md\"' '$I/.megabrain/reviewed.json' &&
    grep -q 'skills/core/review-contract.md' '$I/.megabrain/reviewed.json'"

echo "- an added working rule" >> "$I/AGENTS.md"
check "an edited AGENTS.md shows as changed" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q '^changed  AGENTS.md'"
check "  ...doctor warns about it" doctor_warns "AGENTS.md is changed"
check "  ...without failing conformance" mb doctor --root "$I" --spec-version 0.4.0 --only contract-review
check "  ...review diff shows the added line" sh -c "python3 '$I/scripts/megabrain.py' review diff --root '$I' | grep -q '^+- an added working rule'"

# The hook file is reviewed only when it is tracked, which the template's
# .gitignore allows; make sure of it whatever this tree's template says.
sed 's#^\.claude/$#.claude/*#' "$I/.gitignore" > "$work/gitignore"
printf '%s\n' '!.claude/settings.json' >> "$work/gitignore"
mv "$work/gitignore" "$I/.gitignore"
mkdir -p "$I/.claude"
echo '{"hooks": {}}' > "$I/.claude/settings.json.new"
mv "$I/.claude/settings.json.new" "$I/.claude/settings.json"
echo "# pack" > "$I/skills/packs/new-pack.md"
check "a new procedure shows as added" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q '^added    skills/packs/new-pack.md'"
check "a changed hook file shows as changed" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -Eq '^(added|changed) +.claude/settings.json'"

check "approving one path" mb review approve --root "$I" AGENTS.md
check "  ...clears that path" sh -c "! python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q AGENTS.md"
check "  ...and leaves the others pending" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q new-pack.md"

rm "$I/skills/packs/new-pack.md"
check "approving everything" mb review approve --root "$I"
check "  ...leaves nothing pending" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q '^clean'"

git -C "$I" add -A
git -C "$I" commit -q -m "add: reviewed changes"
cp "$I/.megabrain/reviewed.json" "$work/after-approve.json"
rm "$I/.megabrain/reviewed.json"
check "doctor fails review-marker when the marker is missing" sh -c "! python3 '$I/scripts/megabrain.py' doctor --root '$I' --spec-version 0.4.0 --only review-marker"
check "approve --from-head rebuilds it from the committed state" mb review approve --root "$I" --from-head
check "  ...and the result matches the working-tree approval" sh -c "
    python3 -c 'import json,sys; a=json.load(open(sys.argv[1]))[\"files\"]; b=json.load(open(sys.argv[2]))[\"files\"]; sys.exit(a!=b)' \
        '$work/after-approve.json' '$I/.megabrain/reviewed.json'"

echo "uncommitted" >> "$I/megabrain.md"
mb review approve --root "$I" --from-head >/dev/null
check "--from-head ignores uncommitted edits" sh -c "python3 '$I/scripts/megabrain.py' review status --root '$I' | grep -q '^changed  megabrain.md'"

# --- the sync checks ---------------------------------------------------------

doctor_sync() { python3 "$I/scripts/megabrain.py" doctor --root "$I" --spec-version 0.4.0 --only "$1"; }

cp "$repo_root/template/.claude/settings.json" "$I/.claude/settings.json"
check "a fresh install ships hooks that run sync" sh -c "
    python3 '$I/scripts/megabrain.py' doctor --root '$I' --spec-version 0.4.0 --only sync-hooks | grep -q '^PASS  conforms to 0.4.0\$'"
check "  ...and tracks the hook file" git -C "$I" ls-files --error-unmatch .claude/settings.json
cp "$I/.claude/settings.json" "$work/settings.json"
echo '{"hooks": {}}' > "$I/.claude/settings.json"
check "sync-hooks warns when the hooks are gone" sh -c "
    python3 '$I/scripts/megabrain.py' doctor --root '$I' --spec-version 0.4.0 --only sync-hooks | grep -q 'no Stop hook'"
cp "$work/settings.json" "$I/.claude/settings.json"

echo "notes" > "$I/meeting-draft.md"
check "sync-hygiene warns about a draft at the root" sh -c "
    python3 '$I/scripts/megabrain.py' doctor --root '$I' --spec-version 0.4.0 --only sync-hygiene | grep -q 'meeting-draft.md looks like a draft'"
echo "meeting-draft.md" >> "$I/.git/info/exclude"
check "  ...but not once it is ignored" sh -c "
    ! python3 '$I/scripts/megabrain.py' doctor --root '$I' --spec-version 0.4.0 --only sync-hygiene | grep -q 'meeting-draft'"

echo "conflicting files:" > "$I/.git/megabrain-sync-conflicts.log"
check "sync-conflicts warns while the conflict log exists" sh -c "
    python3 '$I/scripts/megabrain.py' doctor --root '$I' --spec-version 0.4.0 --only sync-conflicts | grep -q 'sync conflict is unresolved'"
check "  ...without failing conformance" doctor_sync sync-conflicts
rm "$I/.git/megabrain-sync-conflicts.log"

echo ""
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed"
    exit 1
fi
echo "all checks passed"

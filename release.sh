#!/bin/bash
# release.sh: publish a release of the Rashad's Access Mods app, Loadstone
# branded with loadstone-profile.json.
#
# The Windows exe is built on GitHub's runners (.github/workflows/build-windows.yml,
# unsigned). The Mac app is built here, signed with the Developer ID
# certificate in the login keychain, notarized with the notarytool keychain
# profile, and stapled; then it goes into a disk image that is signed,
# notarized and stapled too. Both builds come from the same Loadstone commit.
# The release carries the exe, the dmg and a loadstone-release.json listing
# both, which is what running copies read to update themselves.
#
# Running copies offer an update only when the release's Loadstone version is
# newer than their own, so each release needs a newer Loadstone version
# (`version` in Loadstone's Cargo.toml). The tag is v<that version>.
#
# Usage:
#   ./release.sh [--repo <owner/name>] [--ref <loadstone branch, tag or commit>] [--notes-file <file>] [--dry-run]
#
#   --repo        GitHub repository to build Loadstone from (default: bradjrenshaw/loadstone)
#   --ref         Loadstone to build, a branch, tag or commit in that repository (default: master)
#   --notes-file  Release notes in Markdown (default: one line naming the Loadstone version)
#   --dry-run     Build, sign, notarize and check everything, leave it in dist/, publish nothing
#
# Environment overrides:
#   LOADSTONE_DIR         Loadstone checkout (default: ../loadstone beside this repo)
#   LOADSTONE_BUILD_TREE  Worktree the Mac app is built in, kept between runs so
#                         builds are incremental
#                         (default: ~/Library/Caches/rashads-access-mods/loadstone)
#   SIGN_IDENTITY         codesign identity (default: the Developer ID Application certificate)
#   NOTARY_PROFILE        notarytool keychain profile (default: notary)

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app_name="Rashad's Access Mods"
bundle_id="com.rashad.accessmods"
exe_name="RashadsAccessMods.exe"
dmg_name="RashadsAccessMods.dmg"
repo_slug="rashadnaqeeb/loadstone-registry"
loadstone_repo="bradjrenshaw/loadstone"
identity="${SIGN_IDENTITY:-Developer ID Application: Rashad Naqeeb (D5L87433H8)}"
notary_profile="${NOTARY_PROFILE:-notary}"
loadstone_dir="${LOADSTONE_DIR:-$here/../loadstone}"
build_tree="${LOADSTONE_BUILD_TREE:-$HOME/Library/Caches/rashads-access-mods/loadstone}"
out="$here/dist"

ref="master"
notes_file=""
dry_run=false
while [ $# -gt 0 ]; do
    case "$1" in
        --repo) loadstone_repo="$2"; shift 2 ;;
        --ref) ref="$2"; shift 2 ;;
        --notes-file) notes_file="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift 2 ;;
        --dry-run) dry_run=true; shift ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done

step() { echo "== $*"; }
fail() { echo "ERROR: $*" >&2; exit 1; }

work="$(mktemp -d "${TMPDIR:-/tmp}/access-mods-release-XXXXXX")"
trap 'rm -rf "$work"' EXIT

# --- Checks before anything is built -----------------------------------------
step "Checking the setup"
[ -n "$notes_file" ] && { [ -s "$notes_file" ] || fail "Release notes file is missing or empty: $notes_file"; }
[ -d "$loadstone_dir/.git" ] || [ -f "$loadstone_dir/.git" ] || fail "No Loadstone checkout at $loadstone_dir (set LOADSTONE_DIR)."
gh auth status >/dev/null 2>&1 || fail "gh is not signed in."
security find-identity -v -p codesigning | grep -qF "\"$identity\"" \
    || fail "Signing identity not in the keychain: $identity"
xcrun notarytool history --keychain-profile "$notary_profile" >/dev/null 2>&1 \
    || fail "notarytool keychain profile \"$notary_profile\" doesn't work (xcrun notarytool store-credentials sets one up)."

# The Windows build checks this repo out on GitHub, so the profile it bakes in
# is the pushed one. Refuse to build from anything else.
git -C "$here" fetch -q origin
[ -z "$(git -C "$here" status --porcelain)" ] || fail "This repo has uncommitted changes; commit and push them first."
[ "$(git -C "$here" rev-parse HEAD)" = "$(git -C "$here" rev-parse origin/main)" ] \
    || fail "This repo isn't level with origin/main; push or pull first."

# --- Which Loadstone ---------------------------------------------------------
# Fetched from the repository GitHub will build from, so the Mac app is built
# from exactly the commit the Windows runner checks out.
sha="$(gh api "repos/$loadstone_repo/commits/$ref" --jq .sha 2>/dev/null)" \
    || fail "Loadstone ref $ref not found on github.com/$loadstone_repo"
git -C "$loadstone_dir" fetch -q "https://github.com/$loadstone_repo.git" "$sha" \
    || fail "Couldn't fetch $sha from github.com/$loadstone_repo"
version="$(git -C "$loadstone_dir" show "$sha:Cargo.toml" | sed -n 's/^version = "\(.*\)"/\1/p' | head -1)"
[ -n "$version" ] || fail "No version in Loadstone's Cargo.toml at $sha"
tag="v$version"
echo "   Loadstone $version at ${sha:0:10} ($loadstone_repo), tag $tag"
if gh release view "$tag" -R "$repo_slug" >/dev/null 2>&1; then
    msg="$tag is already released. Running copies update only to a newer Loadstone version, so this needs one."
    if $dry_run; then echo "   WARNING: $msg"; else fail "$msg"; fi
fi

# --- Start the Windows build on GitHub ----------------------------------------
step "Starting the Windows build on GitHub"
started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
gh workflow run build-windows.yml -R "$repo_slug" --ref main -f loadstone-repo="$loadstone_repo" -f loadstone-ref="$sha" >/dev/null
run_id=""
for _ in $(seq 1 30); do
    run_id="$(gh run list -R "$repo_slug" --workflow build-windows.yml --event workflow_dispatch -L 10 \
        --json databaseId,createdAt --jq "[.[] | select(.createdAt >= \"$started\")] | last | .databaseId // empty")"
    [ -n "$run_id" ] && break
    sleep 2
done
[ -n "$run_id" ] || fail "The Windows build was started but its run didn't show up."
echo "   https://github.com/$repo_slug/actions/runs/$run_id"

# --- Build the Mac app from the same commit ------------------------------------
step "Preparing the Loadstone build tree at $build_tree"
if [ -e "$build_tree/.git" ]; then
    git -C "$build_tree" checkout -q --detach "$sha"
else
    mkdir -p "$(dirname "$build_tree")"
    git -C "$loadstone_dir" worktree prune
    git -C "$loadstone_dir" worktree add -q --detach "$build_tree" "$sha"
fi
rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null 2>&1

"$build_tree/scripts/build_macos_app.sh" --profile "$here/loadstone-profile.json" \
    --name "$app_name" --bundle-id "$bundle_id" --out "$work/app"
app="$work/app/$app_name.app"
[ -d "$app" ] || fail "The Mac build didn't produce $app"

# --- Sign and notarize --------------------------------------------------------
notarize() {
    local file="$1" result id status
    result="$(xcrun notarytool submit "$file" --keychain-profile "$notary_profile" --wait --output-format json)"
    id="$(python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("id",""))' <<<"$result")"
    status="$(python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("status",""))' <<<"$result")"
    if [ "$status" != "Accepted" ]; then
        echo "$result" >&2
        [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$notary_profile" >&2 || true
        fail "Notarization of $(basename "$file") ended as: ${status:-no status}"
    fi
    echo "   notarized $(basename "$file") ($id)"
}

step "Signing $app_name.app"
# Anything executable inside the bundle besides the main binary is signed
# first, innermost out, then the bundle itself.
main_exe="$app/Contents/MacOS/$app_name"
while IFS= read -r -d '' f; do
    [ "$f" = "$main_exe" ] && continue
    file -b "$f" | grep -q Mach-O || continue
    codesign --force --options runtime --timestamp --sign "$identity" "$f"
done < <(find "$app/Contents" -type f -perm -u+x -print0)
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --strict --deep "$app" || fail "Signature check failed on the app."

step "Notarizing the app"
ditto -c -k --keepParent "$app" "$work/app.zip"
notarize "$work/app.zip"
xcrun stapler staple -q "$app"

step "Building, signing and notarizing $dmg_name"
image_root="$work/image"
mkdir "$image_root"
ditto "$app" "$image_root/$app_name.app"
ln -s /Applications "$image_root/Applications"
dmg="$work/$dmg_name"
hdiutil create -quiet -volname "$app_name" -srcfolder "$image_root" -fs HFS+ -format UDZO -ov "$dmg"
codesign --force --timestamp --sign "$identity" "$dmg"
notarize "$dmg"
xcrun stapler staple -q "$dmg"

step "Checking Gatekeeper accepts both"
spctl --assess --type exec -vv "$app" 2>&1 | grep -q "source=Notarized Developer ID" \
    || { spctl --assess --type exec -vv "$app" >&2 || true; fail "Gatekeeper doesn't accept the app as notarized."; }
spctl --assess --type open --context context:primary-signature -vv "$dmg" 2>&1 | grep -q "source=Notarized Developer ID" \
    || { spctl --assess --type open --context context:primary-signature -vv "$dmg" >&2 || true; fail "Gatekeeper doesn't accept the disk image as notarized."; }
echo "   both are Notarized Developer ID"

# --- Collect the Windows build -------------------------------------------------
step "Waiting for the Windows build"
gh run watch "$run_id" -R "$repo_slug" --exit-status >/dev/null 2>&1 || true
conclusion="$(gh run view "$run_id" -R "$repo_slug" --json jobs \
    --jq '[.jobs[] | select(.name | test("windows"))] | first | .conclusion // empty')"
[ "$conclusion" = "success" ] \
    || fail "The Windows build didn't succeed (${conclusion:-unknown}): https://github.com/$repo_slug/actions/runs/$run_id"
gh run download "$run_id" -R "$repo_slug" -n installer-windows -D "$work/windows"
[ -f "$work/windows/$exe_name" ] || fail "The Windows build has no $exe_name"

# --- The release manifest ------------------------------------------------------
step "Writing loadstone-release.json"
rm -rf "$out"
mkdir -p "$out"
cp "$work/windows/$exe_name" "$out/$exe_name"
cp "$dmg" "$out/$dmg_name"
python3 -I - "$out" "$version" "$exe_name" "$dmg_name" <<'PY'
import hashlib, json, sys
out, version, exe, dmg = sys.argv[1:]
def entry(name, platform):
    digest = hashlib.sha256(open(f"{out}/{name}", "rb").read()).hexdigest()
    return {"file": name, "loadstoneVersion": version, "sha256": digest, "platform": platform}
windows = entry(exe, "windows")
manifest = {
    "manifestVersion": 1,
    "id": "rashads-access-mods",
    "version": version,
    "artifacts": [],
    # Builds that predate `installers` read only this, as the exe.
    "installer": {k: v for k, v in windows.items() if k != "platform"},
    "installers": [windows, entry(dmg, "macos")],
}
json.dump(manifest, open(f"{out}/loadstone-release.json", "w"), indent=2)
PY
# `loadstone validate` checks mod releases (artifacts, install steps), which
# this isn't. Check what self-update reads instead: one entry per platform,
# each naming a file here with its hash and this Loadstone version.
python3 -I - "$out" "$version" <<'PY' || fail "loadstone-release.json doesn't describe the built files."
import hashlib, json, sys
out, version = sys.argv[1:]
manifest = json.load(open(f"{out}/loadstone-release.json"))
entries = manifest["installers"]
assert sorted(e["platform"] for e in entries) == ["macos", "windows"], "need one windows and one macos entry"
for e in entries:
    digest = hashlib.sha256(open(f"{out}/{e['file']}", "rb").read()).hexdigest()
    assert e["sha256"] == digest, f"{e['file']}: hash mismatch"
    assert e["loadstoneVersion"] == version, f"{e['file']}: version {e['loadstoneVersion']} != {version}"
windows = next(e for e in entries if e["platform"] == "windows")
assert manifest["installer"] == {k: v for k, v in windows.items() if k != "platform"}, "legacy installer block differs"
print("   loadstone-release.json matches both files")
PY

if [ -n "$notes_file" ]; then
    cp "$notes_file" "$work/notes.md"
else
    echo "$app_name, built from Loadstone $version ($loadstone_repo ${sha:0:10})." > "$work/notes.md"
fi

if $dry_run; then
    step "Dry run: nothing published"
    echo "   $out/$exe_name"
    echo "   $out/$dmg_name"
    echo "   $out/loadstone-release.json"
    exit 0
fi

# --- Publish and check ---------------------------------------------------------
step "Publishing $tag"
gh release create "$tag" -R "$repo_slug" --target main --title "$app_name $version" \
    --notes-file "$work/notes.md" \
    "$out/$exe_name" "$out/$dmg_name" "$out/loadstone-release.json"

step "Checking the published assets"
mkdir "$work/published"
gh release download "$tag" -R "$repo_slug" -D "$work/published"
for f in "$exe_name" "$dmg_name" loadstone-release.json; do
    cmp -s "$out/$f" "$work/published/$f" || fail "Published $f differs from the one built."
done
latest="$(gh release view -R "$repo_slug" --json tagName --jq .tagName)"
[ "$latest" = "$tag" ] || fail "$tag is published but GitHub's latest release is $latest; running copies read the latest."
echo "Released $tag: https://github.com/$repo_slug/releases/tag/$tag"

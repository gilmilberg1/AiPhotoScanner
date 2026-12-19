#!/usr/bin/env bash
# Signs the newest draft release's PhotoSearch.apk with the app's permanent key,
# outside GitHub, and commits only the signature difference (public, a few KB)
# to release-signatures/. Pushing that commit runs publish.yml, which rebuilds
# the signed APK from the draft, checks the certificate and publishes it as the
# latest release, so it installs over the previous version.
#
#   tool/sign_release.sh KEYSTORE.p12 KEY.properties [TAG]
#
# The key never goes into this public repository. Needs gh, jq, apksigner, xdelta3.
# SIGNED_COPY=path keeps a copy of the signed APK.
set -euo pipefail
KS="$1"; PROPS="$2"; TAG="${3:-}"
REPO="${REPO:-gilmilberg1/AiPhotoScanner}"
EXPECTED_SHA256="efb129c929c6f6addbb8052b727170310fbadd9a16f53ff1303b8680af6344f9"
prop() { grep "^$1=" "$PROPS" | cut -d= -f2-; }
ROOT=$(git rev-parse --show-toplevel)
WORK=$(mktemp -d)
gh api "repos/$REPO/releases?per_page=30" > "$WORK/releases.json"
if [ -z "$TAG" ]; then
  TAG=$(jq -r '[.[] | select(.draft)][0].tag_name' "$WORK/releases.json")
fi
[ -n "$TAG" ] && [ "$TAG" != "null" ] || { echo "no draft release"; exit 1; }
ASSET=$(jq -r --arg t "$TAG" '.[] | select(.tag_name==$t) | .assets[] | select(.name=="PhotoSearch.apk") | .id' "$WORK/releases.json")
echo "Draft $TAG, asset $ASSET"
gh api "repos/$REPO/releases/assets/$ASSET" -H "Accept: application/octet-stream" > "$WORK/built.apk"
apksigner sign --ks "$KS" --ks-type PKCS12 --ks-key-alias "$(prop keyAlias)" \
  --ks-pass "pass:$(prop storePassword)" --key-pass "pass:$(prop keyPassword)" \
  --out "$WORK/PhotoSearch.apk" "$WORK/built.apk"
GOT=$(apksigner verify --print-certs "$WORK/PhotoSearch.apk" | awk -F': ' '/certificate SHA-256 digest/{print $2; exit}')
[ "$GOT" = "$EXPECTED_SHA256" ] || { echo "unexpected certificate $GOT"; exit 1; }
mkdir -p "$ROOT/release-signatures"
xdelta3 -e -9 -f -s "$WORK/built.apk" "$WORK/PhotoSearch.apk" "$ROOT/release-signatures/$TAG.xd3"
sha256sum "$WORK/PhotoSearch.apk" | cut -d' ' -f1 > "$ROOT/release-signatures/$TAG.sha256"
if [ -n "${SIGNED_COPY:-}" ]; then cp "$WORK/PhotoSearch.apk" "$SIGNED_COPY"; fi
rm -rf "$WORK"
git -C "$ROOT" add release-signatures
git -C "$ROOT" commit -q -m "Signature for $TAG (permanent key)"
echo "Committed release-signatures/$TAG.xd3; push to publish."

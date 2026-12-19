#!/usr/bin/env bash
# Signs the newest draft release's PhotoSearch.apk with the app's permanent key
# and publishes it as the latest release, so it installs over the previous one.
#
#   tool/sign_release.sh KEYSTORE.p12 KEY.properties [TAG]
#
# The key never goes into this public repository. Needs gh, apksigner, keytool.
set -euo pipefail
KS="$1"; PROPS="$2"; TAG="${3:-}"
REPO="${REPO:-gilmilberg1/AiPhotoScanner}"
EXPECTED_SHA256="${EXPECTED_SHA256:-efb129c929c6f6addbb8052b727170310fbadd9a16f53ff1303b8680af6344f9}"
prop() { grep "^$1=" "$PROPS" | cut -d= -f2-; }
STOREPASS="$(prop storePassword)"; KEYPASS="$(prop keyPassword)"; ALIAS="$(prop keyAlias)"

if [ -z "$TAG" ]; then
  TAG=$(gh api "repos/$REPO/releases?per_page=20" --jq '[.[] | select(.draft)][0].tag_name')
fi
[ -n "$TAG" ] && [ "$TAG" != "null" ] || { echo "no draft release"; exit 1; }
REL=$(gh api "repos/$REPO/releases?per_page=20" --jq ".[] | select(.tag_name==\"$TAG\") | .id")
ASSET=$(gh api "repos/$REPO/releases/$REL/assets" --jq '.[] | select(.name=="PhotoSearch.apk") | .id')
WORK=$(mktemp -d)
echo "Release $TAG ($REL), asset $ASSET"
gh api "repos/$REPO/releases/assets/$ASSET" -H "Accept: application/octet-stream" > "$WORK/in.apk"

apksigner sign --ks "$KS" --ks-type PKCS12 --ks-key-alias "$ALIAS" \
  --ks-pass "pass:$STOREPASS" --key-pass "pass:$KEYPASS" \
  --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
  --out "$WORK/PhotoSearch.apk" "$WORK/in.apk"
GOT=$(apksigner verify --print-certs "$WORK/PhotoSearch.apk" | awk -F': ' '/certificate SHA-256 digest/{print $2; exit}')
[ "$GOT" = "$EXPECTED_SHA256" ] || { echo "unexpected certificate $GOT"; exit 1; }
echo "Signed: certificate SHA-256 $GOT"

gh api -X DELETE "repos/$REPO/releases/assets/$ASSET"
UPLOAD="https://uploads.github.com/repos/$REPO/releases/$REL/assets?name=PhotoSearch.apk"
gh api -X POST "$UPLOAD" -H "Content-Type: application/vnd.android.package-archive" \
  --input "$WORK/PhotoSearch.apk" --jq '.browser_download_url'
gh api -X PATCH "repos/$REPO/releases/$REL" -F draft=false -f make_latest=true --jq '.html_url'
rm -rf "$WORK"

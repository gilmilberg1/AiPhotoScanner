#!/usr/bin/env bash
set -eu
bt=$ANDROID_HOME/build-tools/36.0.0
"$bt/apksigner" verify --verbose --print-certs "$1"
"$bt/aapt" dump badging "$1" | grep -E "^(package|application-label:|sdkVersion|targetSdkVersion|native-code|launchable-activity|uses-permission)"
unzip -l "$1" | grep -E 'lib(onnxruntime|flutter|app|c\+\+_shared).*so$|assets/models/'
sha256sum "$1"

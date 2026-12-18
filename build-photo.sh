#!/usr/bin/env bash
# Tested with Flutter 3.50.3, JDK 21, Gradle 9.3.1 and Android SDK 36.
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to Android SDK}"
bash models.sh
flutter pub get --enforce-lockfile
printf 'sdk.dir=%s\nflutter.sdk=%s\nflutter.buildMode=release\nflutter.versionCode=4\nflutter.versionName=0.2.1\n' "$ANDROID_HOME" "$(dirname "$(dirname "$(realpath "$(command -v flutter)")")")" >android/local.properties
# Compile the plugin against the pinned SDK in an isolated build directory.
python3 - <<'PY'
import json,pathlib,shutil
p=next(x for x in json.load(open('.flutter-plugins-dependencies'))['plugins']['android'] if x['name']=='path_provider_android')
dest=pathlib.Path('android/.gradle/local-provider')
shutil.copytree(pathlib.Path(p['path'])/'android',dest,dirs_exist_ok=True)
f=dest/'build.gradle.kts'
t=f.read_text().replace('flutter.compileSdkVersion','36').replace('flutter.minSdkVersion','24')
if '@file:Suppress' not in t:t='@file:Suppress("DEPRECATION")\n'+t
f.write_text(t)
PY
(cd android && gradle :app:assembleRelease -Pandroid.enableJetifier=false --max-workers=2 -PskipDependencyChecks=true -Pdisable-abi-filtering=true -Ptarget-platform=android-arm,android-arm64 -Pbase-application-name=android.app.Application -I ../pin.gradle -x lintVitalRelease)
if [[ -n "${UNSIGNED:-}" ]]; then ls -la build/app/outputs/apk/release/; else bash checkapk.sh build/app/outputs/apk/release/app-release.apk; fi

#!/usr/bin/env bash
# بناء الـ APK على جهازك (يحتاج Flutter + Android SDK مثبتين).
# الاستخدام:  CLOUD_URL=https://اسم-مشروعك-default-rtdb.firebaseio.com ./build_apk.sh
set -euo pipefail
cd "$(dirname "$0")"

flutter create --platforms=android --org com.mohamedabdullah.v2 --project-name studyspark .
rm -rf test
python3 tool/patch_android.py
sed -i -E "s#gradle-[0-9.]+-(bin|all)\.zip#gradle-9.5.0-bin.zip#" android/gradle/wrapper/gradle-wrapper.properties
flutter pub get
flutter build apk --release --dart-define=CLOUD_URL="${CLOUD_URL:-https://hamo-a8a89-default-rtdb.asia-southeast1.firebasedatabase.app}"

echo
echo "تم! الملف هنا: build/app/outputs/flutter-apk/app-release.apk"

#!/usr/bin/env bash
# يُنشئ مجلدات المنصات (أندرويد، آيفون، ويندوز، الويب) إن لم تكن موجودة،
# ويضبط اسم التطبيق وإذن الإنترنت لأندرويد.
# يُشغَّل مرة واحدة بعد تنزيل المشروع:  bash tool/prepare_platforms.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="منظومة رصد"

missing=""
for p in android ios web windows; do
  [ -d "$p" ] || missing="$missing,$p"
done
if [ -n "$missing" ]; then
  flutter create --project-name dc_app --org ly.sabri.engineering --platforms="${missing#,}" .
fi
# حذف ملف الاختبار النموذجي الذي يضيفه flutter create (يشير إلى MyApp غير الموجود)
if [ -f test/widget_test.dart ] && grep -q "MyApp" test/widget_test.dart; then
  rm -f test/widget_test.dart
fi

# أندرويد: إذن الإنترنت لنسخة الإصدار، واسم التطبيق
M=android/app/src/main/AndroidManifest.xml
if [ -f "$M" ]; then
  grep -q 'android.permission.INTERNET' "$M" || \
    perl -0pi -e 's/<application/<uses-permission android:name="android.permission.INTERNET"\/>\n    <application/' "$M"
  perl -pi -e "s/android:label=\"[^\"]*\"/android:label=\"$APP_NAME\"/" "$M"
  # فتح روابط التحديث في المتصفح (أندرويد 11 وما بعده)
  grep -q 'android:scheme="https"' "$M" || \
    perl -0pi -e 's#</manifest>#    <queries>\n        <intent>\n            <action android:name="android.intent.action.VIEW" />\n            <data android:scheme="https" />\n        </intent>\n    </queries>\n</manifest>#' "$M"
fi

# أندرويد: فحص lint لنسخة الإصدار يتعطل داخل إضافة url_launcher_android منذ 2026-11-12
# (خلل في أداة lint نفسها: List.removeLast)، فلا يُشغَّل عند بناء الإصدار. لا يمس شيفرة التطبيق.
for G in android/app/build.gradle.kts android/app/build.gradle; do
  [ -f "$G" ] || continue
  grep -q 'checkReleaseBuilds' "$G" && continue
  if [[ "$G" == *.kts ]]; then
    printf '\nandroid {\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n}\n' >> "$G"
  else
    printf '\nandroid {\n    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n}\n' >> "$G"
  fi
done

# آيفون: اسم التطبيق على الشاشة
P=ios/Runner/Info.plist
if [ -f "$P" ]; then
  perl -0pi -e "s/(<key>CFBundleDisplayName<\/key>\s*<string>)[^<]*(<\/string>)/\${1}$APP_NAME\${2}/" "$P"
fi

# الويب: العنوان واتجاه الصفحة
W=web/index.html
if [ -f "$W" ]; then
  perl -pi -e "s/<title>[^<]*<\/title>/<title>$APP_NAME<\/title>/" "$W"
  perl -pi -e 's/<html>/<html lang="ar" dir="rtl">/' "$W"
fi
J=web/manifest.json
if [ -f "$J" ]; then
  perl -pi -e "s/\"name\": \"[^\"]*\"/\"name\": \"$APP_NAME\"/; s/\"short_name\": \"[^\"]*\"/\"short_name\": \"$APP_NAME\"/" "$J"
  perl -pi -e 's/"theme_color": "[^"]*"/"theme_color": "#8A6A1E"/; s/"background_color": "[^"]*"/"background_color": "#FFFFFF"/' "$J"
fi

# الويب: ترويسات أمان تُطبَّق عند النشر على Netlify
if [ -d web ]; then
  cat > web/_headers <<'H'
/*
  X-Frame-Options: DENY
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()
  Strict-Transport-Security: max-age=31536000; includeSubDomains
  Cross-Origin-Opener-Policy: same-origin
  Content-Security-Policy: default-src 'self'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' https://www.gstatic.com; worker-src 'self' blob:; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' data: https://fonts.gstatic.com; img-src 'self' data: blob: https:; connect-src 'self' https://*.supabase.co wss://*.supabase.co https://tile.openstreetmap.org https://fonts.gstatic.com https://fonts.googleapis.com https://www.gstatic.com; frame-ancestors 'none'; base-uri 'self'; object-src 'none'; form-action 'self'
H
fi

# أيقونة التطبيق من ختم المؤسسة لكل المنصات
if command -v flutter >/dev/null 2>&1; then
  flutter pub get >/dev/null
  dart run flutter_launcher_icons
fi

echo "تم تجهيز المنصات: android ios web windows"

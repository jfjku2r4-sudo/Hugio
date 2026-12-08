#!/usr/bin/env python3
"""يُشغَّل بعد `flutter create` مباشرة (من جذر المشروع):
 1) يفعّل core library desugaring (مطلوب لمكتبة الإشعارات)
 2) ينسخ أيقونة التطبيق الجديدة إلى مجلدات mipmap
 3) ينسخ AndroidManifest.xml (أذونات الإشعارات + خدمة الخلفية) فوق الافتراضي
"""
import pathlib
import re
import shutil
import sys

root = pathlib.Path('.')
kts = root / 'android/app/build.gradle.kts'
grv = root / 'android/app/build.gradle'

if kts.exists():
    s = kts.read_text()
    if 'isCoreLibraryDesugaringEnabled' not in s:
        s, n = re.subn(r'(compileOptions\s*\{)', r'\1\n        isCoreLibraryDesugaringEnabled = true', s, count=1)
        if n == 0:
            print('ERROR: compileOptions block not found in build.gradle.kts')
            sys.exit(1)
    if 'coreLibraryDesugaring(' not in s:
        s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")\n}\n'
    kts.write_text(s)
    print('patched', kts)
elif grv.exists():
    s = grv.read_text()
    if 'coreLibraryDesugaringEnabled' not in s:
        s, n = re.subn(r'(compileOptions\s*\{)', r'\1\n        coreLibraryDesugaringEnabled true', s, count=1)
        if n == 0:
            print('ERROR: compileOptions block not found in build.gradle')
            sys.exit(1)
    if 'coreLibraryDesugaring ' not in s:
        s += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.5'\n}\n"
    grv.write_text(s)
    print('patched', grv)
else:
    print('ERROR: android/app/build.gradle(.kts) not found')
    sys.exit(1)

icons = root / 'assets/icons'
res = root / 'android/app/src/main/res'
for d in sorted(icons.glob('mipmap-*')):
    target = res / d.name
    target.mkdir(parents=True, exist_ok=True)
    shutil.copy(d / 'ic_launcher.png', target / 'ic_launcher.png')
    print('icon ->', target / 'ic_launcher.png')

manifest_src = root / 'tool/AndroidManifest.xml'
manifest_dst = root / 'android/app/src/main/AndroidManifest.xml'
if manifest_src.exists():
    shutil.copy(manifest_src, manifest_dst)
    print('manifest ->', manifest_dst)

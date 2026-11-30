import os
import re
import shutil

if os.path.exists("part1.txt") and os.path.exists("part2.txt"):
    p3 = open("part3.txt", "r", encoding="utf-8").read() if os.path.exists("part3.txt") else ""
    with open("part1.txt", "r", encoding="utf-8") as f1, open("part2.txt", "r", encoding="utf-8") as f2:
        with open("lib/screens/home_order_screen.dart", "w", encoding="utf-8") as out:
            out.write(f1.read() + "\n" + f2.read() + "\n" + p3)

# 1. البحث عن logo.png وتركيبه كأيقونة للتطبيق من بره
logo_path = None
for candidate in ["logo.png", "assets/logo.png", "assets/images/logo.png"]:
    if os.path.exists(candidate):
        logo_path = candidate
        break

if logo_path:
    os.makedirs("assets/images", exist_ok=True)
    if logo_path != "assets/images/logo.png":
        shutil.copy(logo_path, "assets/images/logo.png")
    mipmap_dirs = [
        "android/app/src/main/res/mipmap-mdpi",
        "android/app/src/main/res/mipmap-hdpi",
        "android/app/src/main/res/mipmap-xhdpi",
        "android/app/src/main/res/mipmap-xxhdpi",
        "android/app/src/main/res/mipmap-xxxhdpi",
    ]
    for d in mipmap_dirs:
        os.makedirs(d, exist_ok=True)
        shutil.copy(logo_path, os.path.join(d, "ic_launcher.png"))

# 2. إنشاء ملف network_security_config.xml لتشغيل الخرائط بدون حظر
os.makedirs("android/app/src/main/res/xml", exist_ok=True)
net_sec = '''<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <base-config cleartextTrafficPermitted="true">
        <trust-anchors>
            <certificates src="system" />
        </trust-anchors>
    </base-config>
</network-security-config>
'''
with open("android/app/src/main/res/xml/network_security_config.xml", "w", encoding="utf-8") as f:
    f.write(net_sec)

# 3. حذف flutter_ringtone_player من pubspec.yaml
if os.path.exists("pubspec.yaml"):
    with open("pubspec.yaml", "r", encoding="utf-8") as f:
        lines = f.readlines()
    new_lines = [line for line in lines if "flutter_ringtone_player" not in line]
    with open("pubspec.yaml", "w", encoding="utf-8") as f:
        f.writelines(new_lines)

# 4. استبدال أي استدعاء لـ FlutterRingtonePlayer
for root_dir, _, files in os.walk("lib"):
    for file in files:
        if file.endswith(".dart"):
            path = os.path.join(root_dir, file)
            with open(path, "r", encoding="utf-8") as f:
                content = f.read()
            if "flutter_ringtone_player" in content or "FlutterRingtonePlayer" in content:
                content = content.replace("import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';", "import 'package:flutter/services.dart';")
                content = re.sub(r"FlutterRingtonePlayer\(\)?\.play\w*\([^)]*\)", "SystemSound.play(SystemSoundType.alert)", content)
                with open(path, "w", encoding="utf-8") as f:
                    f.write(content)

schema = "".join(["http", ":", "//", "schemas.", "android.", "com/", "apk/", "res/", "android"])

manifest_content = f'''<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="{schema}">
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>
    <uses-permission android:name="android.permission.CALL_PHONE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>

    <application
        android:label="عميل أسماء المصطفى"
        android:name="${{applicationName}}"
        android:icon="@mipmap/ic_launcher"
        android:networkSecurityConfig="@xml/network_security_config"
        android:usesCleartextTraffic="true">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:taskAffinity=""
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data
                android:name="io.flutter.embedding.android.NormalTheme"
                android:resource="@style/NormalTheme"/>
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2"/>
    </application>
    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT"/>
            <data android:mimeType="text/plain"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="whatsapp" />
        </intent>
        <intent>
            <action android:name="android.intent.action.DIAL" />
            <data android:scheme="tel" />
        </intent>
    </queries>

</manifest>
'''

with open("android/app/src/main/AndroidManifest.xml", "w", encoding="utf-8") as f:
    f.write(manifest_content)

if os.path.exists("android/settings.gradle.kts"):
    with open("android/settings.gradle.kts", "r", encoding="utf-8") as f:
        st = f.read()
    if "google-services" not in st:
        st = st.replace("plugins {", 'plugins {\n    id("com.google.gms.google-services") version "4.4.2" apply false', 1)
        with open("android/settings.gradle.kts", "w", encoding="utf-8") as f:
            f.write(st)

if os.path.exists("android/app/build.gradle.kts"):
    with open("android/app/build.gradle.kts", "r", encoding="utf-8") as f:
        gt = f.read()
    gt = gt.replace("flutter.minSdkVersion", "24")
    gt = gt.replace("flutter.compileSdkVersion", "36")
    gt = gt.replace("flutter.targetSdkVersion", "36")
    gt = re.sub(r"compileSdk\s*=\s*\d+", "compileSdk = 36", gt)
    gt = re.sub(r"targetSdk\s*=\s*\d+", "targetSdk = 36", gt)
    if "google-services" not in gt:
        gt = gt.replace("plugins {", 'plugins {\n    id("com.google.gms.google-services")', 1)
    with open("android/app/build.gradle.kts", "w", encoding="utf-8") as f:
        f.write(gt)

os.system("flutter pub get")

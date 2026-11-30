import os
import re

if os.path.exists("part1.txt") and os.path.exists("part2.txt"):
    p3 = open("part3.txt", "r", encoding="utf-8").read() if os.path.exists("part3.txt") else ""
    with open("part1.txt", "r", encoding="utf-8") as f1, open("part2.txt", "r", encoding="utf-8") as f2:
        with open("lib/screens/home_order_screen.dart", "w", encoding="utf-8") as out:
            out.write(f1.read() + "\n" + f2.read() + "\n" + p3)

schema = "".join(["http", ":", "//", "schemas.", "android.", "com/", "apk/", "res/", "android"])

manifest_content = f'''<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="{schema}">
    <uses-permission android:name="android.permission.INTERNET"/>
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
        android:label="أسماء السفير"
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

if os.path.exists("android/build.gradle.kts"):
    with open("android/build.gradle.kts", "r", encoding="utf-8") as f:
        rgt = f.read()
    fix_subprojects = '''
subprojects {
    afterEvaluate {
        if (project.hasProperty("android")) {
            extensions.configure<com.android.build.gradle.BaseExtension>("android") {
                compileSdkVersion(36)
            }
        }
    }
}
'''
    if "compileSdkVersion(36)" not in rgt:
        with open("android/build.gradle.kts", "w", encoding="utf-8") as f:
            f.write(rgt + "\n" + fix_subprojects)

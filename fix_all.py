import os, re

manifest = "android/app/src/main/AndroidManifest.xml"
with open(manifest, "r", encoding="utf-8") as f:
    text = f.read()

text = re.sub(r'android:label="[^"]*"', 'android:label="أسماء المصطفى"', text, count=1)
perms = """
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>
    <uses-permission android:name="android.permission.CALL_PHONE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>
"""
text = text.replace("<application", perms + '\n    <application android:networkSecurityConfig="@xml/network_security_config" android:usesCleartextTraffic="true"', 1)
with open(manifest, "w", encoding="utf-8") as f:
    f.write(text)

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
    if "google-services" not in gt:
        gt = gt.replace("plugins {", 'plugins {\n    id("com.google.gms.google-services")', 1)
    with open("android/app/build.gradle.kts", "w", encoding="utf-8") as f:
        f.write(gt)

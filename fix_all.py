import os
import xml.etree.ElementTree as ET

if os.path.exists("part1.txt") and os.path.exists("part2.txt"):
    p3 = open("part3.txt", "r", encoding="utf-8").read() if os.path.exists("part3.txt") else ""
    with open("part1.txt", "r", encoding="utf-8") as f1, open("part2.txt", "r", encoding="utf-8") as f2:
        with open("lib/screens/home_order_screen.dart", "w", encoding="utf-8") as out:
            out.write(f1.read() + "\n" + f2.read() + "\n" + p3)

manifest = "android/app/src/main/AndroidManifest.xml"
ns_url = "http://android.com"
ET.register_namespace("android", ns_url)
tree = ET.parse(manifest)
root = tree.getroot()
ns = "{" + ns_url + "}"

perms = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_BACKGROUND_LOCATION",
    "android.permission.CAMERA",
    "android.permission.READ_MEDIA_IMAGES",
    "android.permission.CALL_PHONE",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.WAKE_LOCK",
    "android.permission.SCHEDULE_EXACT_ALARM",
    "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"
]

existing = [el.get(ns + "name") for el in root.findall("uses-permission")]
for p in perms:
    if p not in existing:
        el = ET.Element("uses-permission")
        el.set(ns + "name", p)
        root.insert(0, el)

app = root.find("application")
if app is not None:
    app.set(ns + "label", "أسماء السفير")
    app.set(ns + "networkSecurityConfig", "@xml/network_security_config")
    app.set(ns + "usesCleartextTraffic", "true")
    
    # ضمان تفعيل Android v2 embedding
    has_v2 = False
    for meta in app.findall("meta-data"):
        if meta.get(ns + "name") == "flutterEmbedding":
            meta.set(ns + "value", "2")
            has_v2 = True
    if not has_v2:
        meta = ET.SubElement(app, "meta-data")
        meta.set(ns + "name", "flutterEmbedding")
        meta.set(ns + "value", "2")

tree.write(manifest, encoding="utf-8", xml_declaration=True)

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

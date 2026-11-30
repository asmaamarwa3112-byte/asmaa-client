import os, re

# 1. تصحيح نهاية ملف home_order_screen.dart تلقائياً
home_file = "lib/screens/home_order_screen.dart"
if os.path.exists(home_file):
    with open(home_file, "r", encoding="utf-8") as f:
        code = f.read()
    # إذا كان الملف مقصوصاً أو ينقصه قوس الإغلاق النهائي
    if "SizedBox(width: double.infinity, height: 54" not in code:
        cut_idx = code.find("            SizedBox(\n              width: double.infinity,\n              height: 48,")
        if cut_idx != -1:
            code = code[:cut_idx] + """            SizedBox(
              width: double.infinity, height: 48,
              child: ElevatedButton.icon(
                onPressed: _openMap,
                icon: const Icon(Icons.my_location),
                label: Text('تحديد الموقع - ${_distanceKm.toStringAsFixed(1)} كم'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey.shade800, foregroundColor: Colors.white),
              ),
            ),
            const SizedBox(height: 12),
            TextField(controller: _nameCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'اسم العميل', filled: true, fillColor: Color(0xFF1E1E1E))),
            const SizedBox(height: 10),
            TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, onChanged: (v) => _refreshPreviousOrdersCount(v), style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'رقم الهاتف', filled: true, fillColor: Color(0xFF1E1E1E))),
            const SizedBox(height: 10),
            TextField(controller: _detailsCtrl, maxLines: 3, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'تفاصيل الطلب والعنوان', filled: true, fillColor: Color(0xFF1E1E1E))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickPrescription(ImageSource.camera), icon: const Icon(Icons.camera_alt, color: Color(0xFFFFB300)), label: const Text('تصوير روشتة', style: TextStyle(color: Colors.white)))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickPrescription(ImageSource.gallery), icon: const Icon(Icons.photo_library, color: Color(0xFFFFB300)), label: const Text('من الاستوديو', style: TextStyle(color: Colors.white)))),
            ]),
            if (_prescriptionImage != null) const Padding(padding: EdgeInsets.only(top: 8), child: Text('تم إرفاق صورة بنجاح', style: TextStyle(color: Colors.greenAccent))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: _promoCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'كود الخصم', filled: true, fillColor: Color(0xFF1E1E1E)))),
              const SizedBox(width: 8),
              ElevatedButton(onPressed: _applyPromoCode, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFB300), foregroundColor: Colors.black), child: const Text('تطبيق')),
            ]),
            if (_promoMessage.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_promoMessage, style: const TextStyle(color: Colors.greenAccent))),
            const SizedBox(height: 14),
            Container(
              width: double.infinity, padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFF1E1E1E), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFFB300))),
              child: Text('الإجمالي: ${fare['finalPrice']} ج.م - الدفع نقدي', style: const TextStyle(color: Color(0xFFFFB300), fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity, height: 54,
              child: ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _sendOrder,
                icon: const Icon(Icons.send),
                label: _isSubmitting ? const CircularProgressIndicator(color: Colors.white) : const Text('تأكيد وإرسال الطلب', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE65100), foregroundColor: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}"""
    while code.count("(") > code.count(")"):
        code += "\n    );"
    while code.count("{") > code.count("}"):
        code += "\n}"
    with open(home_file, "w", encoding="utf-8") as f:
        f.write(code)

# 2. ضبط الأذونات والخرائط و Firebase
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

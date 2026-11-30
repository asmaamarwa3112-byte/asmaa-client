import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ClientHelpers {
  static bool soundEnabled = true;

  // 1. نغمة تنبيه مسموعة حقيقية
  static Future<void> playSound({bool isSuccess = false}) async {
    if (!soundEnabled) return;
    try {
      await SystemSound.play(SystemSoundType.click);
      if (isSuccess) {
        await FlutterRingtonePlayer().playNotification(asAlarm: false);
      }
    } catch (_) {}
  }

  // 2. حفظ واسترجاع بيانات العميل محلياً
  static Future<void> saveClientProfile({
    required String name,
    required String phone,
    String? zone,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('client_name', name);
    await prefs.setString('client_phone', phone);
    if (zone != null) await prefs.setString('client_zone', zone);
  }

  static Future<Map<String, String>> loadClientProfile() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'name': prefs.getString('client_name') ?? '',
      'phone': prefs.getString('client_phone') ?? '',
      'zone': prefs.getString('client_zone') ?? '',
    };
  }

  // 3. حساب المسافة بالكيلومتر
  static double calculateDistanceKm(
      double lat1, double lon1, double lat2, double lon2) {
    const p = 0.017453292519943295;
    final a = 0.5 -
        cos((lat2 - lat1) * p) / 2 +
        cos(lat1 * p) * cos(lat2 * p) * (1 - cos((lon2 - lon1) * p)) / 2;
    return 12742 * asin(sqrt(a));
  }

  // 4. التحقق من كود الخصم من Firebase (promo_codes)
  static Future<Map<String, dynamic>> validatePromoCode(String code) async {
    final cleanCode = code.trim().toUpperCase();
    if (cleanCode.isEmpty) {
      return {'valid': false, 'message': 'أدخل كود الخصم أولاً'};
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('promo_codes')
          .where('code', isEqualTo: cleanCode)
          .where('isActive', isEqualTo: true)
          .limit(1)
          .get();

      if (snap.docs.isEmpty) {
        return {'valid': false, 'message': 'كود الخصم غير صحيح أو منتهي'};
      }
      final data = snap.docs.first.data();
      final double percent = (data['discountPercent'] ?? 0).toDouble();
      final double fixed = (data['discountAmount'] ?? 0).toDouble();
      return {
        'valid': true,
        'percent': percent,
        'fixed': fixed,
        'message': percent > 0
            ? 'تم تطبيق خصم ${percent.toInt()}% بنجاح!'
            : 'تم تطبيق خصم ${fixed.toInt()} ج.م بنجاح!',
      };
    } catch (e) {
      return {'valid': false, 'message': 'تعذر التحقق من الكود: $e'};
    }
  }

  // 5. التسعيرة الموحدة + خصم أول طلبات/مشاوير + كود الخصم
  static Map<String, dynamic> calculateFare({
    required String orderType, // 'ride' لـ وصلني مشوار | 'normal' لباقي الطلبات
    required double distanceKm,
    int previousOrdersCount = 0,
    double promoPercent = 0.0,
    double promoFixed = 0.0,
  }) {
    int billedKm = distanceKm <= 0 ? 1 : distanceKm.ceil();
    double basePrice = 0.0;
    double autoDiscount = 0.0;
    String autoDiscountLabel = '';

    if (orderType == 'ride') {
      // وصلني مشوار: 25 ج.م لأول 3 كم + 5 ج.م لأي كم إضافي
      basePrice = billedKm <= 3 ? 25.0 : 25.0 + ((billedKm - 3) * 5.0);
      // خصم 10% لأول مشوارين
      if (previousOrdersCount < 2) {
        autoDiscount = basePrice * 0.10;
        autoDiscountLabel = 'خصم 10% لأول مشوارين';
      }
    } else {
      // باقي الطلبات: 40 ج.م أساسي + 3 ج.م لأي كم إضافي
      basePrice = billedKm <= 1 ? 40.0 : 40.0 + ((billedKm - 1) * 3.0);
      // خصم 15% لأول 3 طلبات
      if (previousOrdersCount < 3) {
        autoDiscount = basePrice * 0.15;
        autoDiscountLabel = 'خصم 15% لأول 3 طلبات';
      }
    }

    double afterAuto = basePrice - autoDiscount;
    double promoDiscount = 0.0;
    if (promoPercent > 0) {
      promoDiscount = afterAuto * (promoPercent / 100.0);
    } else if (promoFixed > 0) {
      promoDiscount = promoFixed;
    }

    double finalPrice = (afterAuto - promoDiscount);
    if (finalPrice < 10) finalPrice = 10; // حد أدنى آمن

    return {
      'billedKm': billedKm,
      'basePrice': basePrice.ceilToDouble(),
      'autoDiscount': autoDiscount.floorToDouble(),
      'autoDiscountLabel': autoDiscountLabel,
      'promoDiscount': promoDiscount.floorToDouble(),
      'finalPrice': finalPrice.ceilToDouble(),
      'paymentMethod': 'نقدي (كاش)',
    };
  }
}

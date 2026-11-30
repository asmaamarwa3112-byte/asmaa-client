import 'dart:convert';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class ClientHelpers {
  static final AudioPlayer _audioPlayer = AudioPlayer();
  static bool isSoundEnabled = true;

  // رقم دعم العملاء المعتمد (واتساب)
  static const String supportPhone = '01275232580';
  static const String supportWhatsAppInternational = '201275232580';

  /// تهيئة إعدادات الصوت عند فتح التطبيق
  static Future<void> initSoundSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      isSoundEnabled = prefs.getBool('client_sound_enabled') ?? true;
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);
    } catch (_) {}
  }

  /// تبديل حالة الصوت (تفعيل / كتم) مع تشغيل نغمة تأكيد فورية
  static Future<bool> toggleSound() async {
    isSoundEnabled = !isSoundEnabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('client_sound_enabled', isSoundEnabled);
    } catch (_) {}

    if (isSoundEnabled) {
      await playNotificationSound(forceTest: true);
    }
    return isSoundEnabled;
  }

  /// تشغيل نغمة الإشعارات والطلبات (يعمل بملف الصوت + صوت النظام لضمان عدم الصمت أبداً)
  static Future<void> playNotificationSound({
    String assetName = 'sounds/notification.mp3',
    bool forceTest = false,
  }) async {
    if (!isSoundEnabled && !forceTest) return;

    try {
      // 1. اهتزاز خفيف + صوت النظام الفوري
      await HapticFeedback.heavyImpact();
      await SystemSound.play(SystemSoundType.alert);

      // 2. تشغيل ملف الصوت من مجلد assets
      await _audioPlayer.stop();
      await _audioPlayer.setVolume(1.0);
      await _audioPlayer.play(AssetSource(assetName));
    } catch (_) {
      // في حال عدم وجود الملف في assets يظل صوت النظام والاهتزاز يعملان
      try {
        await SystemSound.play(SystemSoundType.click);
      } catch (_) {}
    }
  }

  /// فتح محادثة واتساب مباشرة مع رقم الدعم الفني 01275232580
  static Future<void> openSupportWhatsApp({String? customMessage}) async {
    final msg = Uri.encodeComponent(
      customMessage ?? 'السلام عليكم، أحتاج مساعدة بخصوص طلبي في تطبيق أسماء المصطفى.',
    );
    final whatsappUri = Uri.parse('https://wa.me');
    final telUri = Uri.parse('tel:$supportPhone');

    if (await canLaunchUrl(whatsappUri)) {
      await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
    } else if (await canLaunchUrl(telUri)) {
      await launchUrl(telUri);
    }
  }

  /// حساب المسافة الجغرافية المباشرة بالكيلومتر (مع معامل انحناء الطرق في مصر 1.25)
  static double calculateApproxRoadDistanceKm(LatLng p1, LatLng p2) {
    const double earthRadius = 6371.0;
    final double dLat = _degToRad(p2.latitude - p1.latitude);
    final double dLon = _degToRad(p2.longitude - p1.longitude);

    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_degToRad(p1.latitude)) *
            cos(_degToRad(p2.latitude)) *
            sin(dLon / 2) *
            sin(dLon / 2);

    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    final double straightKm = earthRadius * c;
    return double.parse((straightKm * 1.25).toStringAsFixed(2));
  }

  static double _degToRad(double deg) => deg * (pi / 180.0);

  /// حساب المسافة الفعلية على الطرق (OSRM) بداية من موقع الكابتن -> الوجهة الأولى -> الوجهة الأخيرة
  static Future<Map<String, dynamic>> calculateFullTripRoute({
    LatLng? captainLocation,
    required LatLng firstDestination, // نقطة الاستلام / الوجهة الأولى
    required LatLng lastDestination,  // نقطة التسليم / الوجهة الأخيرة
  }) async {
    double captainToFirstKm = 0.0;
    double firstToLastKm = 0.0;
    List<LatLng> routePoints = [];

    try {
      // بناء إحداثيات المسار بالترتيب: الكابتن (إن وجد) -> الوجهة الأولى -> الوجهة الأخيرة
      final List<LatLng> waypoints = [];
      if (captainLocation != null) {
        waypoints.add(captainLocation);
      }
      waypoints.add(firstDestination);
      waypoints.add(lastDestination);

      final coordsString = waypoints
          .map((p) => '${p.longitude},${p.latitude}')
          .join(';');

      final url = Uri.parse(
        'https://project-osrm.org',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final route = data['routes'][0];
          final legs = route['legs'] as List;

          if (captainLocation != null && legs.length >= 2) {
            captainToFirstKm = (legs[0]['distance'] as num) / 1000.0;
            firstToLastKm = (legs[1]['distance'] as num) / 1000.0;
          } else if (legs.isNotEmpty) {
            firstToLastKm = (legs[0]['distance'] as num) / 1000.0;
          }

          final coords = route['geometry']['coordinates'] as List;
          routePoints = coords
              .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
              .toList();
        }
      }
    } catch (_) {
      // في حال تعذر الاتصال بخادم الخرائط نستخدم الحساب التقريبي الدقيق
      if (captainLocation != null) {
        captainToFirstKm = calculateApproxRoadDistanceKm(captainLocation, firstDestination);
      }
      firstToLastKm = calculateApproxRoadDistanceKm(firstDestination, lastDestination);
      routePoints = [
        if (captainLocation != null) captainLocation,
        firstDestination,
        lastDestination,
      ];
    }

    if (firstToLastKm == 0.0) {
      if (captainLocation != null) {
        captainToFirstKm = calculateApproxRoadDistanceKm(captainLocation, firstDestination);
      }
      firstToLastKm = calculateApproxRoadDistanceKm(firstDestination, lastDestination);
    }

    final double totalDistanceKm = double.parse(
      (captainToFirstKm + firstToLastKm).toStringAsFixed(2),
    );

    return {
      'captainToFirstKm': double.parse(captainToFirstKm.toStringAsFixed(2)),
      'firstToLastKm': double.parse(firstToLastKm.toStringAsFixed(2)),
      'totalDistanceKm': totalDistanceKm,
      'routePoints': routePoints,
    };
  }

  /// حساب التسعيرة بناءً على المسافة الإجمالية وإعدادات التسعير من الإدارة
  static double calculateDeliveryPrice({
    required double totalDistanceKm,
    double baseFare = 20.0,
    double pricePerKm = 5.0,
    double discountPercent = 0.0,
    double discountFixed = 0.0,
  }) {
    double rawPrice = baseFare + (totalDistanceKm * pricePerKm);
    if (discountPercent > 0) {
      rawPrice = rawPrice - (rawPrice * (discountPercent / 100.0));
    }
    if (discountFixed > 0) {
      rawPrice = rawPrice - discountFixed;
    }
    if (rawPrice < 15.0) rawPrice = 15.0; // الحد الأدنى للتوصيل
    return rawPrice.ceilToDouble();
  }
}

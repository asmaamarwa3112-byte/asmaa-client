import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class ClientHelpers {
  static bool isSoundEnabled = true;

  // الإعدادات الديناميكية المرتبطة بلوحة الإدارة (app_config/master)
  static String supportPhone = '01275232580';
  static String supportWhatsAppInternational = '201275232580';

  static double normalBasePrice = 40.0;
  static double normalBaseKm = 5.0;
  static double normalExtraKmPrice = 3.0;

  static double rideBasePrice = 25.0;
  static double rideBaseKm = 3.0;
  static double rideExtraKmPrice = 5.0;

  // مكسب الإدارة (5 ج أساسي + 1 ج لكل كيلو زيادة) - قابل للتعديل من الإدارة
  static double adminBaseFee = 5.0;
  static double adminExtraKmFee = 1.0;

  /// مزامنة جميع الإعدادات والتسعيرة والدعم لحظياً من تطبيق الإدارة
  static Future<void> syncAdminConfig() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('master')
          .get();
      if (doc.exists && doc.data() != null) {
        final d = doc.data()!;
        normalBasePrice = (d['normalBasePrice'] ?? 40.0).toDouble();
        normalBaseKm = (d['normalBaseKm'] ?? 5.0).toDouble();
        normalExtraKmPrice = (d['normalExtraKmPrice'] ?? 3.0).toDouble();
        rideBasePrice = (d['rideBasePrice'] ?? 25.0).toDouble();
        rideBaseKm = (d['rideBaseKm'] ?? 3.0).toDouble();
        rideExtraKmPrice = (d['rideExtraKmPrice'] ?? 5.0).toDouble();
        adminBaseFee = (d['adminBaseFee'] ?? 5.0).toDouble();
        adminExtraKmFee = (d['adminExtraKmFee'] ?? 1.0).toDouble();
        if (d['supportPhone'] != null && d['supportPhone'].toString().isNotEmpty) {
          supportPhone = d['supportPhone'].toString();
          final clean = supportPhone.replaceAll(RegExp(r'[^0-9]'), '');
          supportWhatsAppInternational = clean.startsWith('0') ? '2$clean' : clean;
        }
      }
    } catch (_) {}
  }

  /// حساب تكلفة التوصيل للعميل
  static double calculateDeliveryFee(double distanceKm, {bool isRide = false}) {
    if (isRide) {
      if (distanceKm <= rideBaseKm) return rideBasePrice;
      final extra = (distanceKm - rideBaseKm).ceil();
      return rideBasePrice + (extra * rideExtraKmPrice);
    } else {
      if (distanceKm <= normalBaseKm) return normalBasePrice;
      final extra = (distanceKm - normalBaseKm).ceil();
      return normalBasePrice + (extra * normalExtraKmPrice);
    }
  }

  /// حساب مكسب الإدارة (5 ج أساسي + 1 ج لكل كيلو زيادة)
  static double calculateAdminProfit(double distanceKm, {bool isRide = false}) {
    final baseKm = isRide ? rideBaseKm : normalBaseKm;
    if (distanceKm <= baseKm) return adminBaseFee;
    final extra = (distanceKm - baseKm).ceil();
    return adminBaseFee + (extra * adminExtraKmFee);
  }

  static Future<void> initSoundSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      isSoundEnabled = prefs.getBool('client_sound_enabled') ?? true;
    } catch (_) {}
  }

  static Future<bool> toggleSound() async {
    isSoundEnabled = !isSoundEnabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('client_sound_enabled', isSoundEnabled);
    } catch (_) {}
    if (isSoundEnabled) await playNotificationSound(forceTest: true);
    return isSoundEnabled;
  }

  static Future<void> playNotificationSound({String assetName = '', bool forceTest = false}) async {
    if (!isSoundEnabled && !forceTest) return;
    try {
      await HapticFeedback.heavyImpact();
      await SystemSound.play(SystemSoundType.alert);
      await Future.delayed(const Duration(milliseconds: 180));
      await SystemSound.play(SystemSoundType.click);
    } catch (_) {}
  }

  static Future<void> playSound([String? type]) async => await playNotificationSound();
  static Future<Map<String, dynamic>> loadClientProfile() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final doc = await FirebaseFirestore.instance.collection('clients').doc(user.uid).get();
        if (doc.exists && doc.data() != null) return doc.data()!;
        return {
          'uid': user.uid,
          'name': user.displayName ?? 'عميل',
          'email': user.email ?? '',
          'phone': user.phoneNumber ?? '',
        };
      }
    } catch (_) {}
    return {'name': 'عميل', 'phone': '', 'email': ''};
  }

  /// فتح محادثة واتساب مباشرة مع رقم الدعم الفني 01275232580 بدون فشل
  static Future<bool> openSupportWhatsApp({String? customMessage}) async {
    final msg = Uri.encodeComponent(
      customMessage ?? 'السلام عليكم، أحتاج مساعدة بخصوص طلبي في تطبيق أسماء المصطفى.',
    );
    final waScheme = Uri.parse('whatsapp://send?phone=$supportWhatsAppInternational&text=$msg');
    final waWeb = Uri.parse('https://wa.me');
    final telUri = Uri.parse('tel:$supportPhone');

    try {
      if (await canLaunchUrl(waScheme)) {
        return await launchUrl(waScheme, mode: LaunchMode.externalApplication);
      }
      if (await launchUrl(waWeb, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {}

    try {
      return await launchUrl(telUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  static double calculateApproxRoadDistanceKm(LatLng p1, LatLng p2) {
    const double earthRadius = 6371.0;
    final double dLat = _degToRad(p2.latitude - p1.latitude);
    final double dLon = _degToRad(p2.longitude - p1.longitude);
    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_degToRad(p1.latitude)) * cos(_degToRad(p2.latitude)) * sin(dLon / 2) * sin(dLon / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return double.parse((earthRadius * c * 1.3).toStringAsFixed(2));
  }

  static double _degToRad(double deg) => deg * (pi / 180.0);

  /// حساب المسافة الفعلية على الطرق (OSRM API الصحيح) + رسم المسار
  static Future<Map<String, dynamic>> calculateFullTripRoute({
    LatLng? captainLocation,
    required LatLng firstDestination,
    required LatLng lastDestination,
  }) async {
    double captainToFirstKm = 0.0;
    double firstToLastKm = 0.0;
    List<LatLng> routePoints = [];

    try {
      final List<LatLng> waypoints = [];
      if (captainLocation != null) waypoints.add(captainLocation);
      waypoints.add(firstDestination);
      waypoints.add(lastDestination);

      final coordsString = waypoints.map((p) => '${p.longitude},${p.latitude}').join(';');
      final url = Uri.parse(
        'https://project-osrm.org',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final routes = data['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final route = routes[0];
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

          final totalKm = double.parse((captainToFirstKm + firstToLastKm).toStringAsFixed(2));
          return {
            'captainToFirstKm': double.parse(captainToFirstKm.toStringAsFixed(2)),
            'firstToLastKm': double.parse(firstToLastKm.toStringAsFixed(2)),
            'totalKm': totalKm,
            'routePoints': routePoints,
          };
        }
      }
    } catch (_) {}

    if (captainLocation != null) {
      captainToFirstKm = calculateApproxRoadDistanceKm(captainLocation, firstDestination);
    }
    firstToLastKm = calculateApproxRoadDistanceKm(firstDestination, lastDestination);
    final totalKm = double.parse((captainToFirstKm + firstToLastKm).toStringAsFixed(2));

    return {
      'captainToFirstKm': captainToFirstKm,
      'firstToLastKm': firstToLastKm,
      'totalKm': totalKm,
      'routePoints': [
        if (captainLocation != null) captainLocation,
        firstDestination,
        lastDestination,
      ],
    };
  }
    static double calculateDeliveryPrice({
    double? totalDistanceKm,
    double? distanceKm,
    bool? isRideService,
    bool isRide = false,
    double? discountPercent,
    double? discountFixed,
    Map<String, dynamic>? config,
  }) {
    final dist = totalDistanceKm ?? distanceKm ?? 0.0;
    final ride = isRideService ?? isRide;
    final pct = discountPercent ?? 0.0;
    final fixed = discountFixed ?? 0.0;
    double price;
    if (ride) {
      final base = ((config?['rideBasePrice'] ?? 25) as num).toDouble();
      final baseKm = ((config?['rideBaseKm'] ?? 3) as num).toDouble();
      final extra = ((config?['rideExtraPerKm'] ?? 5) as num).toDouble();
      price = dist <= baseKm ? base : base + ((dist - baseKm).ceil() * extra);
    } else {
      final base = ((config?['normalBasePrice'] ?? 40) as num).toDouble();
      final baseKm = ((config?['normalBaseKm'] ?? 5) as num).toDouble();
      final extra = ((config?['normalExtraPerKm'] ?? 3) as num).toDouble();
      price = dist <= baseKm ? base : base + ((dist - baseKm).ceil() * extra);
    }
        if (pct > 0) price = price * (1 - (pct / 100));
    if (fixed > 0) price = (price - fixed) < 0 ? 0 : (price - fixed);
    return double.parse(price.toStringAsFixed(1));
  }
  static Future<void> openExternalMap(double lat, double lng) async {
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '$lat,$lng',
    });
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  static Future<void> callPhone(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

    static Future<void> callPhone(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    }
    
  }
}


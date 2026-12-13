import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class LatLng {
  final double latitude;
  final double longitude;
  const LatLng(this.latitude, this.longitude);
}

class ClientHelpers {
  static bool isSoundEnabled = true;

  static String supportPhone = '01275232580';
  static String supportWhatsAppInternational = '201275232580';
  static String aboutText =
      'أسماء المصطفى للتوصيل هي منظومة مصرية متكاملة لتوصيل الطلبات والمشاوير في جميع المناطق والزونات بأعلى سرعة وأمان.';

  static double normalBasePrice = 40.0;
  static double normalBaseKm = 5.0;
  static double normalExtraKmPrice = 3.0;
  static double adminBaseFee = 5.0;
  static double adminExtraKmFee = 1.0;

  static double bikeBaseFare = 10.0;
  static double bikeKmPrice = 5.0;
  static double bikeMinutePrice = 1.0;
  static double bikeMinFare = 35.0;
  static double bikeAdminFixedFee = 5.0;
  static double bikeAdminKmFee = 1.0;

  static double carBaseFare = 20.0;
  static double carKmPrice = 8.0;
  static double carMinutePrice = 2.0;
  static double carMinFare = 70.0;
  static double carAdminFixedFee = 10.0;
  static double carAdminKmFee = 1.0;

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
        adminBaseFee = (d['adminBaseFee'] ?? 5.0).toDouble();
        adminExtraKmFee = (d['adminExtraKmFee'] ?? 1.0).toDouble();

        bikeBaseFare = (d['bikeBaseFare'] ?? 10.0).toDouble();
        bikeKmPrice = (d['bikeKmPrice'] ?? 5.0).toDouble();
        bikeMinutePrice = (d['bikeMinutePrice'] ?? 1.0).toDouble();
        bikeMinFare = (d['bikeMinFare'] ?? 35.0).toDouble();
        bikeAdminFixedFee = (d['bikeAdminFixedFee'] ?? 5.0).toDouble();
        bikeAdminKmFee = (d['bikeAdminKmFee'] ?? 1.0).toDouble();

        carBaseFare = (d['carBaseFare'] ?? 20.0).toDouble();
        carKmPrice = (d['carKmPrice'] ?? 8.0).toDouble();
        carMinutePrice = (d['carMinutePrice'] ?? 2.0).toDouble();
        carMinFare = (d['carMinFare'] ?? 70.0).toDouble();
        carAdminFixedFee = (d['carAdminFixedFee'] ?? 10.0).toDouble();
        carAdminKmFee = (d['carAdminKmFee'] ?? 1.0).toDouble();

        if (d['aboutText'] != null && d['aboutText'].toString().trim().isNotEmpty) {
          aboutText = d['aboutText'].toString().trim();
        }
        if (d['supportPhone'] != null && d['supportPhone'].toString().isNotEmpty) {
          supportPhone = d['supportPhone'].toString();
          final clean = supportPhone.replaceAll(RegExp(r'[^0-9]'), '');
          supportWhatsAppInternational = clean.startsWith('0') ? '2$clean' : clean;
        }
      }
    } catch (_) {}
  }

  static double calculateDeliveryFee(
    double distanceKm, {
    bool isRide = false,
    String vehicleType = 'bike',
    double durationMinutes = 0.0,
  }) {
    if (isRide) {
      if (vehicleType == 'car') {
        final raw = carBaseFare +
            (distanceKm * carKmPrice) +
            (durationMinutes * carMinutePrice);
        return max(raw, carMinFare).ceilToDouble();
      } else {
        final raw = bikeBaseFare +
            (distanceKm * bikeKmPrice) +
            (durationMinutes * bikeMinutePrice);
        return max(raw, bikeMinFare).ceilToDouble();
      }
    } else {
      if (distanceKm <= normalBaseKm) return normalBasePrice;
      final extra = (distanceKm - normalBaseKm).ceil();
      return normalBasePrice + (extra * normalExtraKmPrice);
    }
  }
  static double calculateAdminProfit(
    double distanceKm, {
    bool isRide = false,
    String vehicleType = 'bike',
  }) {
    if (isRide) {
      final fixed = vehicleType == 'car' ? carAdminFixedFee : bikeAdminFixedFee;
      final perKm = vehicleType == 'car' ? carAdminKmFee : bikeAdminKmFee;
      return double.parse((fixed + (distanceKm * perKm)).toStringAsFixed(2));
    } else {
      if (distanceKm <= normalBaseKm) return adminBaseFee;
      final extra = (distanceKm - normalBaseKm).ceil();
      return adminBaseFee + (extra * adminExtraKmFee);
    }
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
      await FlutterRingtonePlayer().playNotification(looping: false, volume: 1.0, asAlarm: false);
    } catch (_) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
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
          'name': user.displayName ?? '',
          'email': user.email ?? '',
          'phone': user.phoneNumber ?? '',
          'address': '',
        };
      }
    } catch (_) {}
    return {'name': '', 'phone': '', 'email': '', 'address': ''};
  }

    static Future<bool> openSupportWhatsApp({String? customMessage}) async {
    final msg = Uri.encodeComponent(
      customMessage ?? 'السلام عليكم، أحتاج مساعدة بخصوص طلبي في تطبيق أسماء المصطفى.',
    );
    final cleanPhone = supportWhatsAppInternational.replaceAll(RegExp(r'[^0-9]'), '');
    final intlPhone = cleanPhone.startsWith('0') ? '2$cleanPhone' : cleanPhone;

    final appUri = Uri.parse('whatsapp://send?phone=$intlPhone&text=$msg');
    final webUri = Uri.https('wa.me', '/$intlPhone', {'text': customMessage ?? 'السلام عليكم، أحتاج مساعدة بخصوص طلبي في تطبيق أسماء المصطفى.'});
    final telUri = Uri.parse('tel:$supportPhone');

    try {
      if (await launchUrl(appUri, mode: LaunchMode.externalApplication)) return true;
    } catch (_) {}

    try {
      if (await launchUrl(webUri, mode: LaunchMode.externalApplication)) return true;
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
  static Future<Map<String, dynamic>> calculateFullTripRoute({
    LatLng? captainLocation,
    required LatLng firstDestination,
    required LatLng lastDestination,
  }) async {
    double captainToFirstKm = 0.0;
    double firstToLastKm = 0.0;
    double durationMinutes = 0.0;
    List<LatLng> routePoints = [];

    try {
      final List<LatLng> waypoints = [];
      if (captainLocation != null) waypoints.add(captainLocation);
      waypoints.add(firstDestination);
      waypoints.add(lastDestination);
            final coordsString = waypoints.map((dynamic p) => '${p.longitude},${p.latitude}').join(';');
            final url = Uri.https(
        'routing.openstreetmap.de',
        '/routed-car/route/v1/driving/$coordsString',
        {'overview': 'full', 'geometries': 'geojson'},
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
            durationMinutes = (legs[1]['duration'] as num) / 60.0;
          } else if (legs.isNotEmpty) {
            firstToLastKm = (legs[0]['distance'] as num) / 1000.0;
            durationMinutes = (legs[0]['duration'] as num) / 60.0;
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
            'durationMinutes': double.parse(durationMinutes.toStringAsFixed(1)),
            'routePoints': routePoints,
          };
        }
      }
    } catch (_) {}

    if (captainLocation != null) {
      captainToFirstKm = calculateApproxRoadDistanceKm(captainLocation, firstDestination);
    }
    firstToLastKm = calculateApproxRoadDistanceKm(firstDestination, lastDestination);
    durationMinutes = double.parse((firstToLastKm * 2.5).toStringAsFixed(1));
    final totalKm = double.parse((captainToFirstKm + firstToLastKm).toStringAsFixed(2));

    return {
      'captainToFirstKm': captainToFirstKm,
      'firstToLastKm': firstToLastKm,
      'totalKm': totalKm,
      'durationMinutes': durationMinutes,
      'routePoints': <LatLng>[
        if (captainLocation != null) captainLocation,
        firstDestination,
        lastDestination,
      ],
    };
  } 
     
   static double calculateDeliveryPrice({
    double totalDistanceKm = 1.0,
    bool isRide = false,
    bool? isRideService,
    String vehicleType = 'bike',
    double durationMinutes = 0.0,
    double discountPercent = 0.0,
    double discountFixed = 0.0,
  }) {
    double price = calculateDeliveryFee(
      totalDistanceKm,
      isRide: isRideService ?? isRide,
      vehicleType: vehicleType,
      durationMinutes: durationMinutes,
    );
    if (discountPercent > 0) {
      price = price * (1 - (discountPercent / 100));
    }
    if (discountFixed > 0) {
      price = (price - discountFixed).clamp(0.0, double.infinity);
    }
    return price.ceilToDouble();
  }


  static Future<void> callPhone(String phone) async {
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  static Future<void> openExternalMap(double lat, double lng) async {
    final uri = Uri.https('://google.com', '/maps/search/', {
      'api': '1',
      'query': '$lat,$lng',
    });
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

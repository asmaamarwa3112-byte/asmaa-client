import 'dart:convert';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

class ClientHelpers {
  static final AudioPlayer _player = AudioPlayer();
  static final FlutterLocalNotificationsPlugin _notif = FlutterLocalNotificationsPlugin();

  static Future<void> initNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _notif.initialize(initSettings);
    try {
      await FirebaseMessaging.instance.requestPermission();
      FirebaseMessaging.onMessage.listen((msg) {
        playAlert();
      });
    } catch (_) {}
  }

  static Future<void> requestPermissionsOnce() async {
    await [Permission.location, Permission.notification, Permission.camera, Permission.microphone].request();
  }

  static Future<void> playClick() async {
    try {
      await _player.stop();
      await _player.play(AssetSource('click.mp3'));
    } catch (_) {}
  }

  static Future<void> playSound() => playClick();
  static Future<void> playNotificationSound() => playAlert();

  static Future<void> playAlert() async {
    try {
      await _player.stop();
      await _player.play(AssetSource('alert.mp3'));
    } catch (_) {}
  }

  static String generatePin4() => (1000 + Random().nextInt(9000)).toString();

  static Future<String> getAddressFromLatLng(LatLng pt) async {
    try {
      final uri = Uri.parse(
        'https://openstreetmap.org{pt.latitude}&lon=${pt.longitude}&accept-language=ar',
      );
      final res = await http.get(uri, headers: {'User-Agent': 'AsmaaClientApp/1.0'}).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final addr = data['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final road = addr['road'] ?? addr['pedestrian'] ?? addr['suburb'] ?? '';
          final area = addr['neighbourhood'] ?? addr['city_district'] ?? addr['city'] ?? addr['town'] ?? '';
          final combined = [road, area].where((e) => e.toString().trim().isNotEmpty).join(' - ');
          if (combined.isNotEmpty) return combined;
        }
        if ((data['display_name'] ?? '').toString().isNotEmpty) {
          return data['display_name'].toString().split(',').take(3).join(' - ');
        }
      }
    } catch (_) {}
    return 'موقع محدد على الخريطة (${pt.latitude.toStringAsFixed(4)}, ${pt.longitude.toStringAsFixed(4)})';
  }

  static double calculateApproxRoadDistanceKm(LatLng a, LatLng b) {
    final meters = Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);
    return (meters / 1000.0) * 1.3;
  }

  static Future<Map<String, dynamic>> calculateFullTripRoute({
    LatLng? captainLocation,
    LatLng? pickupLocation,
    LatLng? firstDestination,
    LatLng? lastDestination,
    LatLng? dropoffLocation,
    List<LatLng>? stopLocations,
    List<LatLng>? points,
  }) async {
    final List<LatLng> pts = [];
    if (points != null && points.isNotEmpty) {
      pts.addAll(points);
    } else {
      if (pickupLocation != null) pts.add(pickupLocation);
      if (firstDestination != null) pts.add(firstDestination);
      if (stopLocations != null) pts.addAll(stopLocations);
      if (lastDestination != null) pts.add(lastDestination);
      if (dropoffLocation != null) pts.add(dropoffLocation);
    }

    if (pts.length >= 2) {
      try {
        final coords = pts.map((p) => '${p.longitude},${p.latitude}').join(';');
        final uri = Uri.parse('https://project-osrm.org');
        final res = await http.get(uri).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
            final route = data['routes'][0];
            final double distKm = ((route['distance'] ?? 0) as num).toDouble() / 1000.0;
            final double durMin = ((route['duration'] ?? 0) as num).toDouble() / 60.0;
            final List rawCoords = route['geometry']['coordinates'] ?? [];
            final List<LatLng> roadPts = rawCoords
                .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
                .toList();
            return {
              'distanceKm': distKm < 0.5 ? 0.5 : distKm,
              'durationMinutes': durMin < 2 ? 2.0 : durMin,
              'routePoints': roadPts.isNotEmpty ? roadPts : pts,
            };
          }
        }
      } catch (_) {}
    }

    double totalKm = 0;
    for (int i = 0; i < pts.length - 1; i++) {
      totalKm += calculateApproxRoadDistanceKm(pts[i], pts[i + 1]);
    }
    return {
      'distanceKm': totalKm,
      'durationMinutes': (totalKm * 3.0) + 5.0,
      'routePoints': pts,
    };
  }

  static double calculateDeliveryFee(
    double distanceKm, {
    double? durationMinutes,
    bool isRide = false,
    String vehicleType = 'bike',
    Map<String, dynamic>? config,
  }) {
    double base = isRide ? (vehicleType == 'car' ? 12.0 : 8.0) : 15.0;
    double perKm = isRide ? (vehicleType == 'car' ? 5.0 : 3.0) : 3.5;
    final extraKm = distanceKm > 3 ? (distanceKm - 3) : 0.0;
    return base + (extraKm * perKm);
  }

  static Future<void> openWhatsApp(String rawPhone, {String message = ''}) async {
    await playClick();
    var digits = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('0')) digits = '2$digits';
    final uri = Uri.parse('https://wa.me{Uri.encodeComponent(message)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

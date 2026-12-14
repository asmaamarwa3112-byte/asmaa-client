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
  static final FlutterLocalNotificationsPlugin _notif =
      FlutterLocalNotificationsPlugin();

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
    await [
      Permission.location,
      Permission.locationAlways,
      Permission.notification,
      Permission.camera,
      Permission.microphone,
      Permission.phone,
      Permission.ignoreBatteryOptimizations,
    ].request();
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
  static Future<Position?> getCurrentPositionSafe() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String> getAddressFromLatLng(double lat, double lng) async {
    try {
      final url = Uri.parse(
        'https://openstreetmap.org',
      );
      final res = await http.get(
        url,
        headers: {'User-Agent': 'AsmaaAlMustafaClientApp/2.0'},
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final addr = data['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final road = addr['road'] ?? addr['pedestrian'] ?? addr['street'] ?? '';
          final suburb = addr['suburb'] ??
              addr['neighbourhood'] ??
              addr['quarter'] ??
              addr['city_district'] ??
              '';
          final city = addr['city'] ?? addr['town'] ?? addr['state'] ?? '';
          final parts = [road, suburb, city]
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList();
          if (parts.isNotEmpty) return parts.join(' - ');
        }
        final disp = data['display_name']?.toString() ?? '';
        if (disp.isNotEmpty) {
          return disp.split(',').take(3).join(' - ').trim();
        }
      }
    } catch (_) {}
    return 'موقع محدد على الخريطة (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';
  }

  static Future<Map<String, dynamic>> calculateFullTripRoute({
    required LatLng start,
    required LatLng end,
    LatLng? stop,
  }) async {
    final points = <LatLng>[start, if (stop != null) stop, end];
    final coordsStr = points.map((p) => '${p.longitude},${p.latitude}').join(';');

    try {
      final url = Uri.parse(
        'https://project-osrm.org',
      );
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final routes = data['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final route = routes.first;
          final distKm = ((route['distance'] ?? 0) as num).toDouble() / 1000.0;
          final durMin = (((route['duration'] ?? 0) as num).toDouble() / 60.0).ceil();
          final rawCoords = (route['geometry']['coordinates'] as List);
          final poly = rawCoords
              .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
              .toList();

          return {
            'distanceKm': double.parse(distKm.toStringAsFixed(2)),
            'firstToLastKm': double.parse(distKm.toStringAsFixed(2)),
            'durationMinutes': durMin < 1 ? 1 : durMin,
            'routePoints': poly,
            'isRoadRoute': true,
          };
        }
      }
    } catch (_) {}

    // احتياطي ذكي في حالة انقطاع الإنترنت لحظياً فقط
    const distanceCalc = Distance();
    double airKm = 0.0;
    for (int i = 0; i < points.length - 1; i++) {
      airKm += distanceCalc.as(LengthUnit.Kilometer, points[i], points[i + 1]);
    }
    final estimatedRoadKm = double.parse((airKm * 1.35).toStringAsFixed(2));
    final estimatedMin = (estimatedRoadKm * 2.5).ceil();

    return {
      'distanceKm': estimatedRoadKm,
      'firstToLastKm': estimatedRoadKm,
      'durationMinutes': estimatedMin < 2 ? 2 : estimatedMin,
      'routePoints': points,
      'isRoadRoute': false,
    };
  }

  static Future<void> openWhatsApp(String phone, String text) async {
    String clean = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.startsWith('0')) clean = '2$clean';
    final uri = Uri.parse(
      'https://wa.me{Uri.encodeComponent(text)}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
  }

  static Future<void> makePhoneCall(String phone) async {
    final uri = Uri.parse('tel:$phone');
    await launchUrl(uri);
  }
}

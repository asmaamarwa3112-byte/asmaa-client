import 'dart:convert';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class ClientHelpers {
  static const String defaultSupportWhatsapp = '01275232580';
  static final AudioPlayer _player = AudioPlayer();
  static final FlutterLocalNotificationsPlugin _notifs =
      FlutterLocalNotificationsPlugin();

  static Future<void> initNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _notifs.initialize(settings);

    const channel = AndroidNotificationChannel(
      'asmaa_client_alerts_v2',
      'تنبيهات عميل أسماء المصطفى',
      description: 'إشعارات فورية لحالة الطلبات والرسائل',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );
    await _notifs
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  static Future<void> showInstantNotification(String title, String body) async {
    try {
      await playAlert();
      const androidDetails = AndroidNotificationDetails(
        'asmaa_client_alerts_v2',
        'تنبيهات عميل أسماء المصطفى',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
      );
      await _notifs.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title,
        body,
        const NotificationDetails(android: androidDetails),
      );
    } catch (_) {}
  }

  static Future<void> requestPermissionsOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('client_perms_done_v2') == true) return;

    await [
      Permission.location,
      Permission.locationAlways,
      Permission.camera,
      Permission.microphone,
      Permission.notification,
      Permission.phone,
      Permission.ignoreBatteryOptimizations,
    ].request();

    await prefs.setBool('client_perms_done_v2', true);
  }

  static Future<void> playClick() async {
    try {
      await SystemSound.play(SystemSoundType.click);
    } catch (_) {}
  }

  static Future<void> playAlert() async {
    try {
      await HapticFeedback.heavyImpact();
      await _player.play(AssetSource('alert.mp3'));
    } catch (_) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
  }

  static String generatePin4() {
    final rnd = Random();
    return (1000 + rnd.nextInt(9000)).toString();
  }

  static Future<Position?> getCurrentPositionSafe() async {
    try {
      bool enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return null;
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
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  static Future<String> getAddressFromLatLng(double lat, double lng) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'json',
        'lat': lat.toString(),
        'lon': lng.toString(),
        'accept-language': 'ar',
      });
      final res = await http.get(
        uri,
        headers: {'User-Agent': 'AsmaaClientApp/6.0'},
      ).timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final addr = data['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final road = addr['road'] ?? addr['pedestrian'] ?? '';
          final sub = addr['suburb'] ?? addr['neighbourhood'] ?? addr['city_district'] ?? '';
          final city = addr['city'] ?? addr['town'] ?? addr['state'] ?? '';
          final parts = [road, sub, city]
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (parts.isNotEmpty) return parts.join('، ');
        }
        if (data['display_name'] != null) {
          return data['display_name'].toString();
        }
      }
    } catch (_) {}
    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }

  static Future<LatLng?> parseGoogleMapsLink(
    String input, {
    String fallbackPlaceName = '',
  }) async {
    String text = input.trim();

    final urlMatch = RegExp(r'https?://[^\s]+').firstMatch(text);
    if (urlMatch != null) {
      String foundUrl = urlMatch.group(0)!;
      try {
        final res = await http.get(
          Uri.parse(foundUrl),
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 13; SM-G991B) AppleWebKit/537.36',
          },
        ).timeout(const Duration(seconds: 9));
        final finalUrl = res.request?.url.toString() ?? '';
        text = '$text $finalUrl ${res.body}';
      } catch (_) {}
    }

    final patterns = [
      RegExp(r'@(-?\d{2}\.\d{3,}),(-?\d{2}\.\d{3,})'),
      RegExp(r'[?&]q=(-?\d{2}\.\d{3,}),(-?\d{2}\.\d{3,})'),
      RegExp(r'place/(-?\d{2}\.\d{3,}),(-?\d{2}\.\d{3,})'),
      RegExp(r'll=(-?\d{2}\.\d{3,}),(-?\d{2}\.\d{3,})'),
      RegExp(r'\[null,null,(-?\d{2}\.\d{4,}),(-?\d{2}\.\d{4,})\]'),
      RegExp(r'(-?\d{2}\.\d{4,}),\s*(-?\d{2}\.\d{4,})'),
    ];

    LatLng? lastEgyptCoord;
    for (final p in patterns) {
      for (final m in p.allMatches(text)) {
        final lat = double.tryParse(m.group(1)!);
        final lng = double.tryParse(m.group(2)!);
        if (lat != null &&
            lng != null &&
            lat >= 21.5 &&
            lat <= 32.0 &&
            lng >= 24.5 &&
            lng <= 37.0) {
          lastEgyptCoord = LatLng(lat, lng);
        }
      }
      if (lastEgyptCoord != null) return lastEgyptCoord;
    }

    final rawQuery = fallbackPlaceName.trim();
    if (rawQuery.isNotEmpty) {
      final candidates = <String>[
        rawQuery,
        if (rawQuery.contains('،')) rawQuery.split('،').first.trim(),
        if (rawQuery.contains('-')) rawQuery.split('-').first.trim(),
      ];
      for (final q in candidates) {
        if (q.isEmpty) continue;
        try {
          final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
            'q': '$q مصر',
            'format': 'json',
            'countrycodes': 'eg',
            'limit': '1',
          });
          final res = await http
              .get(uri, headers: {'User-Agent': 'AsmaaClientApp/6.0'})
              .timeout(const Duration(seconds: 7));
          if (res.statusCode == 200) {
            final list = jsonDecode(res.body) as List;
            if (list.isNotEmpty) {
              final lat = double.tryParse(list[0]['lat'].toString());
              final lng = double.tryParse(list[0]['lon'].toString());
              if (lat != null &&
                  lng != null &&
                  lat >= 21.5 &&
                  lat <= 32.0 &&
                  lng >= 24.5 &&
                  lng <= 37.0) {
                return LatLng(lat, lng);
              }
            }
          }
        } catch (_) {}
      }
    }

    return null;
  }

  static Future<Map<String, dynamic>> calculateFullTripRoute({
    required LatLng start,
    required LatLng end,
    LatLng? stop,
  }) async {
    final pts = <LatLng>[start, if (stop != null) stop, end];
    final coordsStr = pts.map((p) => '${p.longitude},${p.latitude}').join(';');
    try {
      final uri = Uri.https('router.project-osrm.org', '/route/v1/driving/$coordsStr', {
        'overview': 'false',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final routes = data['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final r = routes[0];
          final distKm = ((r['distance'] as num).toDouble()) / 1000.0;
          final durMin = (((r['duration'] as num).toDouble()) / 60.0).ceil();
          return {
            'distanceKm': double.parse(distKm.toStringAsFixed(2)),
            'durationMinutes': durMin < 1 ? 1 : durMin,
          };
        }
      }
    } catch (_) {}

    double totalMeters = 0;
    const dist = Distance();
    for (int i = 0; i < pts.length - 1; i++) {
      totalMeters += dist.as(LengthUnit.Meter, pts[i], pts[i + 1]);
    }
    final fallbackKm = (totalMeters / 1000.0) * 1.25;
    return {
      'distanceKm': double.parse(fallbackKm.toStringAsFixed(2)),
      'durationMinutes': (fallbackKm * 2.5).ceil().clamp(1, 999),
    };
  }

  static Future<void> openGoogleMapsPicker() async {
    final geoUri = Uri.parse('geo:30.0444,31.2357?q=');
    try {
      await launchUrl(geoUri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  static Future<void> openGoogleMapsTrack(double lat, double lng) async {
    final geoUri = Uri.parse('geo:$lat,$lng?q=$lat,$lng');
    try {
      await launchUrl(geoUri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  static Future<void> openWhatsApp(String phone, String text) async {
    final target = phone.trim().isEmpty ? defaultSupportWhatsapp : phone.trim();
    String clean = target.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.startsWith('01')) clean = '2$clean';
    final encoded = Uri.encodeComponent(text);
    final schemeUrl = phone.trim() == 'SHARE_ONLY'
        ? 'whatsapp://send?text=$encoded'
        : 'whatsapp://send?phone=$clean&text=$encoded';
    try {
      await launchUrl(
        Uri.parse(schemeUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  static Future<void> callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final uri = Uri.parse('tel:$clean');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}

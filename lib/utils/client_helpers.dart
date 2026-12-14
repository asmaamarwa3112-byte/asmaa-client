import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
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
  }

  static Future<void> requestPermissionsOnce() async {
    await [
      Permission.location,
      Permission.notification,
      Permission.camera,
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

  static String generatePin4() {
    final rnd = Random();
    return (1000 + rnd.nextInt(9000)).toString();
  }

  static double calculateApproxRoadDistanceKm(LatLng a, LatLng b) {
    final meters = Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);
    return (meters / 1000.0) * 1.25;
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
    if (digits.startsWith('0')) {
      digits = '2$digits';
    }
    final encoded = Uri.encodeComponent(message);
    final uri = Uri.parse('https://wa.me');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

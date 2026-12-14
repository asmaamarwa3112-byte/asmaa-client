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

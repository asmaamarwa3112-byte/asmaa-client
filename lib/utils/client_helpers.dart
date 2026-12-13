import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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


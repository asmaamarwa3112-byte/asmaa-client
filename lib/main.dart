import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'screens/client_splash_screen.dart';
import 'utils/client_helpers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await ClientHelpers.initSoundSettings();
  runApp(const AsmaaClientApp());
}

class AsmaaClientApp extends StatelessWidget {
  const AsmaaClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'عميل أسماء المصطفى',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
        primaryColor: Colors.amber,
      ),
      home: const ClientSplashScreen(),
    );
  }
}

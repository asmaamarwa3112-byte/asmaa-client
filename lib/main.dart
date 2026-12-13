import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'client_b2b.dart';
import 'utils/client_helpers.dart';
import 'screens/home_order_screen.dart';

const Color kClientPrimary = Color(0xFF880E4F);

String? _clientBootError;

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Firebase.initializeApp();
    } catch (e) {
      _clientBootError = 'خطأ في ربط Firebase:\n$e';
    }
    try {
      await ClientHelpers.initNotifications();
    } catch (_) {}
    runApp(const AsmaaClientApp());
  }, (error, stack) {
    _clientBootError = 'خطأ غير متوقع:\n$error';
  });
}

class AsmaaClientApp extends StatelessWidget {
  const AsmaaClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'أسماء المصطفى',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: kClientPrimary),
        scaffoldBackgroundColor: const Color(0xFFF9F6F8),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const ClientSplashGate(),
    );
  }
}

class ClientSplashGate extends StatefulWidget {
  const ClientSplashGate({super.key});

  @override
  State<ClientSplashGate> createState() => _ClientSplashGateState();
}

class _ClientSplashGateState extends State<ClientSplashGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    await ClientHelpers.requestPermissionsOnce();
    await Future.delayed(const Duration(milliseconds: 800));
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getString('client_id');
    final b2bStoreId = prefs.getString('b2b_store_id');
    if (!mounted) return;
    if (b2bStoreId != null && b2bStoreId.isNotEmpty) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => B2BStorePortalScreen(storeId: b2bStoreId)));
    } else if (clientId != null && clientId.isNotEmpty) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ClientMainShell(clientId: clientId)));
    } else {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const ClientAuthScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_clientBootError != null) {
      return Scaffold(body: Center(child: Text(_clientBootError!, style: const TextStyle(color: Colors.red))));
    }
    return const Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.local_shipping, size: 84, color: kClientPrimary),
            SizedBox(height: 16),
            Text('أسماء المصطفى', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: kClientPrimary)),
            SizedBox(height: 24),
            CircularProgressIndicator(color: kClientPrimary),
          ],
        ),
      ),
    );
  }
}

class ClientAuthScreen extends StatefulWidget {
  const ClientAuthScreen({super.key});

  @override
  State<ClientAuthScreen> createState() => _ClientAuthScreenState();
}

class _ClientAuthScreenState extends State<ClientAuthScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  bool _busy = false;

  Future<void> _enterClient() async {
    await ClientHelpers.playClick();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final addr = _addrCtrl.text.trim();
    if (phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال رقم موبايل صحيح')));
      return;
    }

    setState(() => _busy = true);
    try {
      final db = FirebaseFirestore.instance;
      final prefs = await SharedPreferences.getInstance();

      final existing = await db.collection('clients').where('phone', isEqualTo: phone).limit(1).get();
      if (existing.docs.isNotEmpty) {
        final doc = existing.docs.first;
        final data = doc.data();
        if (data['isBanned'] == true) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حظر هذا الرقم من الإدارة')));
          setState(() => _busy = false);
          return;
        }
        await prefs.setString('client_id', doc.id);
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ClientMainShell(clientId: doc.id)));
        return;
      }

      if (name.isEmpty || addr.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('حساب جديد: يرجى كتابة الاسم والعنوان')));
        setState(() => _busy = false);
        return;
      }

      final ref = await db.collection('clients').add({
        'name': name,
        'phone': phone,
        'address': addr,
        'savedAddresses': [addr],
        'zone': addr,
        'loyaltyPoints': 0,
        'isBanned': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await prefs.setString('client_id', ref.id);
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ClientMainShell(clientId: ref.id)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 34, 22, 110),
          children: [
            const Icon(Icons.local_shipping, size: 78, color: kClientPrimary),
            const SizedBox(height: 10),
            const Text('أسماء المصطفى', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: kClientPrimary)),
            const SizedBox(height: 6),
            const Text('سجّل برقم موبايلك (حساب واحد لكل عميل)', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 24),
            TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الموبايل', prefixIcon: Icon(Icons.phone, color: kClientPrimary), border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'الاسم بالكامل (للتسجيل الجديد)', prefixIcon: Icon(Icons.person, color: kClientPrimary), border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'العنوان بالتفصيل (المنطقة / الشارع / العمارة)', prefixIcon: Icon(Icons.location_on, color: kClientPrimary), border: OutlineInputBorder())),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: _busy ? null : _enterClient,
                child: _busy ? const CircularProgressIndicator(color: Colors.white) : const Text('دخول التطبيق', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ),
            const Divider(height: 36),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: kClientPrimary, width: 1.5),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.storefront, color: kClientPrimary),
              label: const Text('دخول الصيدليات والمتاجر المتعاقدة (B2B)', style: TextStyle(color: kClientPrimary, fontWeight: FontWeight.bold)),
              onPressed: () {
                ClientHelpers.playClick();
                Navigator.push(context, MaterialPageRoute(builder: (_) => const B2BLoginScreen()));
              },
            ),
          ],
        ),
      ),
    );
  }
}

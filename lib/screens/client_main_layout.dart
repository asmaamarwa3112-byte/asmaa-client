import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/client_helpers.dart';
import 'home_order_screen.dart';
import 'orders_history_screen.dart';
import 'client_auth_screen.dart';

class ClientMainLayout extends StatefulWidget {
  const ClientMainLayout({super.key});

  @override
  State<ClientMainLayout> createState() => _ClientMainLayoutState();
}

class _ClientMainLayoutState extends State<ClientMainLayout> {
  int _currentIndex = 0;

  final List<Widget> _pages = const [
    HomeOrderScreen(),
    OrdersHistoryScreen(),
    _MoreAndSupportTab(),
  ];

  @override
  void initState() {
    super.initState();
    ClientHelpers.syncAdminConfig();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        body: IndexedStack(
          index: _currentIndex,
          children: _pages,
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _currentIndex,
          backgroundColor: Colors.white,
          selectedItemColor: const Color(0xFF8E1C58),
          unselectedItemColor: Colors.black54,
          type: BottomNavigationBarType.fixed,
          onTap: (index) {
            ClientHelpers.playSound();
            setState(() => _currentIndex = index);
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_rounded),
              label: 'الرئيسية',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long_rounded),
              label: 'طلباتي',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.menu_rounded),
              label: 'المزيد',
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreAndSupportTab extends StatefulWidget {
  const _MoreAndSupportTab();

  @override
  State<_MoreAndSupportTab> createState() => _MoreAndSupportTabState();
}

class _MoreAndSupportTabState extends State<_MoreAndSupportTab> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _streetCtrl = TextEditingController();
  final _buildingCtrl = TextEditingController();
  final _floorCtrl = TextEditingController();
  final _aptCtrl = TextEditingController();
  final _landmarkCtrl = TextEditingController();
  bool _savingProfile = false;

  static const Color _brandColor = Color(0xFF8E1C58);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _streetCtrl.dispose();
    _buildingCtrl.dispose();
    _floorCtrl.dispose();
    _aptCtrl.dispose();
    _landmarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    await ClientHelpers.syncAdminConfig();
    final prefs = await SharedPreferences.getInstance();
    final savedPhone = prefs.getString('client_phone') ?? prefs.getString('client_id') ?? '';
    final savedName = prefs.getString('client_name') ?? '';
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (data['name'] ?? savedName).toString();
      _phoneCtrl.text = (data['phone'] ?? savedPhone).toString();
      _streetCtrl.text = (data['street'] ?? data['address'] ?? '').toString();
      _buildingCtrl.text = (data['building'] ?? '').toString();
      _floorCtrl.text = (data['floor'] ?? '').toString();
      _aptCtrl.text = (data['apt'] ?? '').toString();
      _landmarkCtrl.text = (data['landmark'] ?? '').toString();
    });
  }

  Future<void> _saveProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final docId = prefs.getString('client_id') ??
        prefs.getString('client_phone') ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    if (docId.isEmpty) return;

    final newName = _nameCtrl.text.trim();
    final newPhone = _phoneCtrl.text.trim();
    if (newName.isEmpty) return;

    setState(() => _savingProfile = true);
    try {
      final fullAddress = [
        if (_streetCtrl.text.trim().isNotEmpty) 'شارع ${_streetCtrl.text.trim()}',
        if (_buildingCtrl.text.trim().isNotEmpty) 'عمارة ${_buildingCtrl.text.trim()}',
        if (_floorCtrl.text.trim().isNotEmpty) 'دور ${_floorCtrl.text.trim()}',
        if (_aptCtrl.text.trim().isNotEmpty) 'شقة ${_aptCtrl.text.trim()}',
        if (_landmarkCtrl.text.trim().isNotEmpty) 'بجوار ${_landmarkCtrl.text.trim()}',
      ].join(' - ');

      final updateData = {
        'name': newName,
        'phone': newPhone.isNotEmpty ? newPhone : docId,
        'address': fullAddress,
        'street': _streetCtrl.text.trim(),
        'building': _buildingCtrl.text.trim(),
        'floor': _floorCtrl.text.trim(),
        'apt': _aptCtrl.text.trim(),
        'landmark': _landmarkCtrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final db = FirebaseFirestore.instance;
      await db.collection('clients').doc(docId).set(updateData, SetOptions(merge: true));
      await db.collection('users').doc(docId).set(updateData, SetOptions(merge: true));
      await prefs.setString('client_name', newName);
      if (newPhone.isNotEmpty) await prefs.setString('client_phone', newPhone);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بياناتك واسمك بنجاح'), backgroundColor: Colors.green),
      );
    } catch (_) {} finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }
  InputDecoration _dec(String label, IconData icon) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12),
        prefixIcon: Icon(icon, color: _brandColor, size: 20),
        filled: true,
        fillColor: const Color(0xFFF6F7F9),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        title: const Text('حسابي والمزيد', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'بياناتي وعنوان التوصيل المحفوظ',
                  style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 12),
                TextField(controller: _nameCtrl, decoration: _dec('الاسم بالكامل', Icons.person)),
                const SizedBox(height: 8),
                TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: _dec('رقم الموبايل', Icons.phone)),
                const SizedBox(height: 8),
                TextField(controller: _streetCtrl, decoration: _dec('اسم الشارع الرئيسي / المنطقة', Icons.add_road)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _buildingCtrl, decoration: _dec('رقم العمارة', Icons.apartment))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _floorCtrl, decoration: _dec('الدور', Icons.stairs))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _aptCtrl, decoration: _dec('الشقة', Icons.door_front_door))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: _landmarkCtrl, decoration: _dec('علامة مميزة بجوارك', Icons.pin_drop)),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandColor,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _savingProfile ? null : _saveProfile,
                  icon: const Icon(Icons.save, color: Colors.white),
                  label: Text(
                    _savingProfile ? 'جاري الحفظ...' : 'حفظ البيانات والعنوان',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.chat, color: Colors.green),
                  title: const Text('تحدث معنا (واتساب الدعم الفني)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(ClientHelpers.supportPhone, style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 15),
                  onTap: () => ClientHelpers.openSupportWhatsApp(),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline, color: _brandColor),
                  title: const Text('عن تطبيق أسماء المصطفى', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('نبذة عن الخدمة والأسعار والتواصل', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 15),
                  onTap: () async {
                    await ClientHelpers.syncAdminConfig();
                    if (!context.mounted) return;
                    showDialog(
                      context: context,
                      builder: (ctx) => Directionality(
                        textDirection: TextDirection.rtl,
                        child: AlertDialog(
                          backgroundColor: Colors.white,
                          title: const Text('عن أسماء المصطفى للتوصيل', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold)),
                          content: SingleChildScrollView(
                            child: Text(
                              ClientHelpers.aboutText,
                              style: const TextStyle(color: Colors.black87, height: 1.6),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('إغلاق', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout, color: Colors.red),
                  title: const Text('تسجيل الخروج', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 14)),
                  onTap: () async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.remove('client_id');
                    await prefs.remove('client_phone');
                    await prefs.remove('client_name');
                    await FirebaseAuth.instance.signOut();
                    if (!context.mounted) return;
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
                      (route) => false,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

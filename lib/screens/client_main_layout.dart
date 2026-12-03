import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../utils/client_helpers.dart';
import 'home_order_screen.dart';
import 'orders_history_screen.dart';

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
        backgroundColor: const Color(0xFF121212),
        body: IndexedStack(
          index: _currentIndex,
          children: _pages,
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _currentIndex,
          backgroundColor: const Color(0xFF1E1E1E),
          selectedItemColor: const Color(0xFFFFFB300),
          unselectedItemColor: Colors.white60,
          onTap: (index) {
            ClientHelpers.playSound();
            setState(() => _currentIndex = index);
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.delivery_dining),
              label: 'طلب جديد',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long),
              label: 'طلباتي',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.menu),
              label: 'المزيد والدعم',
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
  final _addressCtrl = TextEditingController();
  bool _savingProfile = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    await ClientHelpers.syncAdminConfig();
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (data['name'] ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? '').toString();
      _addressCtrl.text = (data['address'] ?? '').toString();
    });
  }

  Future<void> _saveProfile() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    setState(() => _savingProfile = true);
    try {
      await FirebaseFirestore.instance.collection('clients').doc(uid).set({
        'name': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بياناتك بنجاح'), backgroundColor: Colors.green),
      );
    } catch (_) {} finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('حسابي والدعم الفني', style: TextStyle(color: Color(0xFFFFFB300))),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFF1E1E1E),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'بيانات العميل المحفوظة',
                    style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'الاسم بالكامل',
                      labelStyle: TextStyle(color: Colors.white70),
                      prefixIcon: Icon(Icons.person, color: Colors.amber),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'رقم الهاتف',
                      labelStyle: TextStyle(color: Colors.white70),
                      prefixIcon: Icon(Icons.phone, color: Colors.amber),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addressCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'العنوان التفصيلي',
                      labelStyle: TextStyle(color: Colors.white70),
                      prefixIcon: Icon(Icons.home_work, color: Colors.amber),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                    onPressed: _savingProfile ? null : _saveProfile,
                    icon: const Icon(Icons.save, color: Colors.black),
                    label: Text(
                      _savingProfile ? 'جاري الحفظ...' : 'حفظ البيانات',
                      style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFF1E1E1E),
            child: ListTile(
              leading: const Icon(Icons.chat, color: Colors.greenAccent),
              title: const Text('تواصل مع الدعم الفني (واتساب)', style: TextStyle(color: Colors.white)),
              subtitle: Text(ClientHelpers.supportPhone, style: const TextStyle(color: Colors.white60)),
              onTap: () => ClientHelpers.openSupportWhatsApp(),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFF1E1E1E),
            child: ListTile(
              leading: const Icon(Icons.info_outline, color: Color(0xFFFFFB300)),
              title: const Text('عن تطبيق أسماء المصطفى', style: TextStyle(color: Colors.white)),
              subtitle: const Text(
                'اضغط لعرض نبذة عن الخدمة والأسعار والتواصل',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              onTap: () async {
                await ClientHelpers.syncAdminConfig();
                if (!context.mounted) return;
                showDialog(
                  context: context,
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: AlertDialog(
                      backgroundColor: const Color(0xFF1E1E1E),
                      title: const Text('عن أسماء المصطفى للتوصيل', style: TextStyle(color: Colors.amber)),
                      content: SingleChildScrollView(
                        child: Text(
                          ClientHelpers.aboutText,
                          style: const TextStyle(color: Colors.white, height: 1.6),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('إغلاق', style: TextStyle(color: Colors.amber)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFF1E1E1E),
            child: ListTile(
              leading: const Icon(Icons.logout, color: Colors.redAccent),
              title: const Text('تسجيل الخروج', style: TextStyle(color: Colors.redAccent)),
              onTap: () async {
                await FirebaseAuth.instance.signOut();
              },
            ),
          ),
        ],
      ),
    );
  }
}

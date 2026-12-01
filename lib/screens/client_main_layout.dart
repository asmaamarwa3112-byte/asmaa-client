import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/client_helpers.dart';
import 'client_auth_screen.dart';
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
    _WalletAndPromosTab(),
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
          onTap: (index) {
            ClientHelpers.playSound();
            setState(() => _currentIndex = index);
          },
          type: BottomNavigationBarType.fixed,
          backgroundColor: const Color(0xFF1E1E1E),
          selectedItemColor: const Color(0xFFFFB300),
          unselectedItemColor: Colors.white54,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.home_filled), label: 'الرئيسية'),
            BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'طلباتي'),
            BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet), label: 'المحفظة'),
            BottomNavigationBarItem(icon: Icon(Icons.grid_view_rounded), label: 'المزيد'),
          ],
        ),
      ),
    );
  }
}

class _WalletAndPromosTab extends StatelessWidget {
  const _WalletAndPromosTab();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('المحفظة والخصومات'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFE65100), Color(0xFFFF8F00)]),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('طريقة الدفع المعتمدة', style: TextStyle(color: Colors.white70, fontSize: 14)),
                  SizedBox(height: 6),
                  Text('الدفع نقدي (كاش) عند الاستلام',
                      style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('offers').where('isActive', isEqualTo: true).snapshots(),
              builder: (context, snap) {
                if (!snap.hasData || snap.data!.docs.isEmpty) {
                  return const Card(
                    color: Color(0xFF1E1E1E),
                    child: ListTile(
                      leading: Icon(Icons.local_offer, color: Color(0xFFFFB300)),
                      title: Text('عروض أسماء المصطفى الحصرية', style: TextStyle(color: Colors.white)),
                      subtitle: Text('تطبق الخصومات والعروض تلقائياً من الإدارة عند الطلب', style: TextStyle(color: Colors.white60)),
                    ),
                  );
                }
                return Column(
                  children: snap.data!.docs.map((doc) {
                    final d = doc.data() as Map<String, dynamic>;
                    return Card(
                      color: const Color(0xFF1E1E1E),
                      child: ListTile(
                        leading: const Icon(Icons.local_offer, color: Color(0xFFFFB300)),
                        title: Text(d['title'] ?? 'عرض خاص', style: const TextStyle(color: Colors.white)),
                        subtitle: Text(d['description'] ?? '', style: const TextStyle(color: Colors.white60)),
                      ),
                    );
                  }).toList(),
                );
              },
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
  Future<void> _showShareQrDialog() async {
    await ClientHelpers.playSound();
    String appLink = 'https://asmaadelivery.app';
    try {
      final doc = await FirebaseFirestore.instance.collection('app_config').doc('master').get();
      if (doc.exists &&
          doc.data()?['clientAppDownloadUrl'] != null &&
          doc.data()!['clientAppDownloadUrl'].toString().isNotEmpty) {
        appLink = doc.data()!['clientAppDownloadUrl'].toString();
      }
    } catch (_) {}

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            'امسح الكود (Scan Me)',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.amber, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'وجّه كاميرا الهاتف الآخر نحو الكود لتحميل تطبيق أسماء المصطفى للتوصيل فوراً:',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: QrImageView(data: appLink, version: QrVersions.auto, size: 190.0),
              ),
              const SizedBox(height: 10),
              const Text('Scan Me • أسماء المصطفى', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
            ],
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
  }

  Future<void> _editPhoneDialog(String uid, String currentPhone) async {
    final ctrl = TextEditingController(text: currentPhone);
    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text('تحديث رقم الهاتف', style: TextStyle(color: Colors.amber)),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.phone,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(hintText: '01xxxxxxxxx', hintStyle: TextStyle(color: Colors.grey)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
              onPressed: () async {
                final clean = ctrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
                if (clean.length < 10) return;
                await FirebaseFirestore.instance.collection('clients').doc(uid).set({'phone': clean}, SetOptions(merge: true));
                await FirebaseFirestore.instance.collection('users').doc(uid).set({'phone': clean}, SetOptions(merge: true));
                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {});
              },
              child: const Text('حفظ', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text('تسجيل الخروج', style: TextStyle(color: Colors.amber)),
          content: const Text('هل تريد تسجيل الخروج من حسابك؟', style: TextStyle(color: Colors.white70)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('خروج', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    if (confirm == true) {
      await FirebaseAuth.instance.signOut();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
          (route) => false,
        );
      }
    }
  }
  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('حسابي والدعم الفني'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (user != null)
            FutureBuilder<DocumentSnapshot>(
              future: FirebaseFirestore.instance.collection('clients').doc(user.uid).get(),
              builder: (context, snap) {
                final data = snap.data?.data() as Map<String, dynamic>? ?? {};
                final name = data['name'] ?? user.displayName ?? 'عميل أسماء المصطفى';
                final phone = (data['phone'] ?? '').toString();
                final email = (data['realEmail'] ?? data['email'] ?? user.email ?? '').toString();

                return Card(
                  color: const Color(0xFF1E1E1E),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const CircleAvatar(
                              radius: 26,
                              backgroundColor: Colors.amber,
                              child: Icon(Icons.person, color: Colors.black, size: 30),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                                  if (email.isNotEmpty && !email.endsWith('@asmaaclient.com'))
                                    Text(email, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(color: Colors.white12, height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              phone.isEmpty ? 'رقم الهاتف: غير مسجل' : 'رقم الهاتف: $phone',
                              style: TextStyle(color: phone.isEmpty ? Colors.redAccent : Colors.greenAccent, fontSize: 14),
                            ),
                            TextButton.icon(
                              onPressed: () => _editPhoneDialog(user.uid, phone),
                              icon: const Icon(Icons.edit, size: 16, color: Colors.amber),
                              label: const Text('تعديل الرقم', style: TextStyle(color: Colors.amber, fontSize: 12)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          Card(
            color: const Color(0xFF1E1E1E),
            child: ListTile(
              leading: const Icon(Icons.support_agent, color: Color(0xFFFFB300)),
              title: const Text('تواصل مع إدارة أسماء المصطفى', style: TextStyle(color: Colors.white)),
              subtitle: Text('واتساب ومكالمة مباشرة (${ClientHelpers.supportPhone})', style: const TextStyle(color: Colors.white60)),
              onTap: () async {
                await ClientHelpers.playSound();
                if (!context.mounted) return;
                showModalBottomSheet(
                  context: context,
                  backgroundColor: const Color(0xFF1E1E1E),
                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('الدعم الفني (${ClientHelpers.supportPhone})',
                              style: const TextStyle(color: Colors.amber, fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          ListTile(
                            leading: const Icon(Icons.chat, color: Colors.greenAccent),
                            title: const Text('مراسلة عبر واتساب', style: TextStyle(color: Colors.white)),
                            onTap: () async {
                              Navigator.pop(ctx);
                              final ok = await ClientHelpers.openSupportWhatsApp();
                              if (!ok && mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('تعذر فتح واتساب، تأكد من تثبيت التطبيق على هاتفك')),
                                );
                              }
                            },
                          ),
                          ListTile(
                            leading: const Icon(Icons.phone_in_talk, color: Colors.amber),
                            title: const Text('اتصال هاتفي مباشر', style: TextStyle(color: Colors.white)),
                            onTap: () async {
                              Navigator.pop(ctx);
                              final uri = Uri(scheme: 'tel', path: ClientHelpers.supportPhone);
                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            color: const Color(0xFF1E1E1E),
            child: ListTile(
              leading: const Icon(Icons.qr_code_2, color: Colors.amber, size: 28),
              title: const Text('شارك التطبيق (Scan Me - QR Code)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: const Text('انقل التطبيق لهاتف آخر بسهولة بمسح الكود', style: TextStyle(color: Colors.white60)),
              onTap: _showShareQrDialog,
            ),
          ),
          const Card(
            color: Color(0xFF1E1E1E),
            child: ListTile(
              leading: Icon(Icons.info_outline, color: Color(0xFFFFB300)),
              title: Text('عن تطبيق أسماء المصطفى', style: TextStyle(color: Colors.white)),
              subtitle: Text('أسرع خدمة توصيل ومشاوير في منطقتك — الإصدار 1.0', style: TextStyle(color: Colors.white60)),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade800,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _logout,
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text('تسجيل الخروج', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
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
    _WalletAndPromosTab(),
    _MoreAndSupportTab(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
          BottomNavigationBarItem(
            icon: Icon(Icons.home_filled),
            label: 'الرئيسية',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long),
            label: 'طلباتي',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.account_balance_wallet),
            label: 'المحفظة',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.grid_view_rounded),
            label: 'المزيد',
          ),
        ],
      ),
    );
  }
}

// تبويب المحفظة والخصومات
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
                gradient: const LinearGradient(
                  colors: [Color(0xFFE65100), Color(0xFFFF8F00)],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('طريقة الدفع المعتمدة',
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                  SizedBox(height: 6),
                  Text('الدفع نقدي (كاش) عند الاستلام',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Card(
              color: Color(0xFF1E1E1E),
              child: ListTile(
                leading: Icon(Icons.local_offer, color: Color(0xFFFFB300)),
                title: Text('خصم 15% على الطلبات',
                    style: TextStyle(color: Colors.white)),
                subtitle: Text('مفعل تلقائياً لأول 3 طلبات (مطاعم، ماركت، صيدليات)',
                    style: TextStyle(color: Colors.white60)),
              ),
            ),
            const Card(
              color: Color(0xFF1E1E1E),
              child: ListTile(
                leading: Icon(Icons.directions_car, color: Color(0xFFFFB300)),
                title: Text('خصم 10% على المشاوير',
                    style: TextStyle(color: Colors.white)),
                subtitle: Text('مفعل تلقائياً لأول مشوارين في قسم وصلني مشوار',
                    style: TextStyle(color: Colors.white60)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// تبويب المزيد والدعم
class _MoreAndSupportTab extends StatelessWidget {
  const _MoreAndSupportTab();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('المزيد'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: const Color(0xFF1E1E1E),
            child: ListTile(
              leading: const Icon(Icons.support_agent, color: Color(0xFFFFB300)),
              title: const Text('تواصل مع إدارة أسماء المصطفى',
                  style: TextStyle(color: Colors.white)),
              subtitle: const Text('للدعم الفني والشكاوى والاقتراحات',
                  style: TextStyle(color: Colors.white60)),
                      onTap: () async {
          await ClientHelpers.playSound();
          if (!context.mounted) return;
          showModalBottomSheet(
            context: context,
            backgroundColor: const Color(0xFF1E1E1E),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            builder: (ctx) => Directionality(
              textDirection: TextDirection.rtl,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'تواصل مع الدعم الفني (01275232580)',
                      style: TextStyle(color: Colors.amber, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      leading: const Icon(Icons.chat, color: Colors.greenAccent),
                      title: const Text('مراسلة عبر واتساب', style: TextStyle(color: Colors.white)),
                      onTap: () {
                        Navigator.pop(ctx);
                        ClientHelpers.openSupportWhatsApp();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.phone_in_talk, color: Colors.amber),
                      title: const Text('اتصال هاتفي مباشر', style: TextStyle(color: Colors.white)),
                      onTap: () async {
                        Navigator.pop(ctx);
                        final uri = Uri(scheme: 'tel', path: '01275232580');
                        if (await canLaunchUrl(uri)) await launchUrl(uri);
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
          const Card(
            color: Color(0xFF1E1E1E),
            child: ListTile(
              leading: Icon(Icons.info_outline, color: Color(0xFFFFB300)),
              title: Text('عن تطبيق أسماء المصطفى',
                  style: TextStyle(color: Colors.white)),
              subtitle: Text('أسرع خدمة توصيل ومشاوير في منطقتك — الإصدار 1.0',
                  style: TextStyle(color: Colors.white60)),
            ),
          ),
        ],
      ),
    );
  }
}

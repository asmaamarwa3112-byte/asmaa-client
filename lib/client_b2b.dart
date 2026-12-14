import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'screens/client_auth_screen.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'utils/client_helpers.dart';
import 'main.dart';

class B2BLoginScreen extends StatefulWidget {
  const B2BLoginScreen({super.key});

  @override
  State<B2BLoginScreen> createState() => _B2BLoginScreenState();
}

class _B2BLoginScreenState extends State<B2BLoginScreen> {
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    await ClientHelpers.playClick();
    final ph = _phoneCtrl.text.trim();
    final pw = _passCtrl.text.trim();
    if (ph.isEmpty || pw.isEmpty) return;
    setState(() => _busy = true);
    try {
      final q = await FirebaseFirestore.instance
          .collection('stores')
          .where('phone', isEqualTo: ph)
          .where('password', isEqualTo: pw)
          .limit(1)
          .get();
      if (q.docs.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('بيانات المتجر أو الصيدلية غير صحيحة')));
      } else {
        final doc = q.docs.first;
        if (doc.data()['isActive'] == false) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إيقاف حساب المتجر من الإدارة')));
          setState(() => _busy = false);
          return;
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('b2b_store_id', doc.id);
        if (!mounted) return;
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => B2BStorePortalScreen(storeId: doc.id)),
          (_) => false,
        );
      }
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
      appBar: AppBar(title: const Text('بوابة الصيدليات والمتاجر (B2B)'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 34, 22, 110),
          children: [
            const Icon(Icons.storefront, size: 78, color: kClientPrimary),
            const SizedBox(height: 12),
            const Text('تسجيل دخول شركاء أسماء المصطفى', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: kClientPrimary)),
            const SizedBox(height: 22),
            TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم هاتف المتجر / الصيدلية', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder())),
            const SizedBox(height: 20),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
                onPressed: _busy ? null : _login,
                child: _busy ? const CircularProgressIndicator(color: Colors.white) : const Text('دخول بوابة المتجر', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class B2BStorePortalScreen extends StatefulWidget {
  final String storeId;
  const B2BStorePortalScreen({super.key, required this.storeId});

  @override
  State<B2BStorePortalScreen> createState() => _B2BStorePortalScreenState();
}

class _B2BStorePortalScreenState extends State<B2BStorePortalScreen> {
  int _tab = 0;
  String _tier = 'near';
  final _custNameCtrl = TextEditingController();
  final _custPhoneCtrl = TextEditingController();
  final _dropCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _photoB64 = '';
  bool _sending = false;

  Future<void> _pickPhoto(ImageSource src) async {
    await ClientHelpers.playClick();
    final xfile = await ImagePicker().pickImage(source: src, imageQuality: 45, maxWidth: 800);
    if (xfile == null) return;
    final bytes = await xfile.readAsBytes();
    setState(() => _photoB64 = base64Encode(bytes));
  }

  Future<void> _logout() async {
    await ClientHelpers.playClick();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('b2b_store_id');
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => ClientAuthScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('stores').doc(widget.storeId).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (!snap.data!.exists) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _logout());
          return const Scaffold(body: Center(child: Text('جاري الخروج...')));
        }
        final store = snap.data!.data() as Map<String, dynamic>;
        final storeName = (store['name'] ?? 'متجر متعاقد').toString();
        final storeAddr = (store['address'] ?? '').toString();
        final storeZone = (store['zone'] ?? 'عام').toString();

        final double pNear = (store['priceNear'] ?? 15).toDouble();
        final double cNear = (store['cashNear'] ?? 15).toDouble();
        final double dNear = (store['driverNear'] ?? 12).toDouble();

        final double pMid = (store['priceMid'] ?? 22).toDouble();
        final double cMid = (store['cashMid'] ?? 22).toDouble();
        final double dMid = (store['driverMid'] ?? 18).toDouble();

        final double pFar = (store['priceFar'] ?? 30).toDouble();
        final double cFar = (store['cashFar'] ?? 30).toDouble();
        final double dFar = (store['driverFar'] ?? 25).toDouble();

        final double selPrice = _tier == 'near' ? pNear : (_tier == 'mid' ? pMid : pFar);
        final double selCash = _tier == 'near' ? cNear : (_tier == 'mid' ? cMid : cFar);
        final double selDriver = _tier == 'near' ? dNear : (_tier == 'mid' ? dMid : dFar);

        return Scaffold(
          appBar: AppBar(
            title: Text(storeName),
            backgroundColor: kClientPrimary,
            foregroundColor: Colors.white,
            actions: [IconButton(icon: const Icon(Icons.logout), onPressed: _logout)],
          ),
          body: SafeArea(
            child: _tab == 0
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
                    children: [
                      const Text('اختر شريحة المسافة لطلب التوصيل:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kClientPrimary)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _tierCard('near', 'قريب', pNear)),
                          const SizedBox(width: 6),
                          Expanded(child: _tierCard('mid', 'متوسط', pMid)),
                          const SizedBox(width: 6),
                          Expanded(child: _tierCard('far', 'بعيد', pFar)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(controller: _custPhoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم هاتف الزبون', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      TextField(controller: _custNameCtrl, decoration: const InputDecoration(labelText: 'اسم الزبون (اختياري)', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      TextField(controller: _dropCtrl, decoration: const InputDecoration(labelText: 'عنوان توصيل الزبون بالتفصيل', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      TextField(controller: _notesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات أو قيمة التحصيل من الزبون', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.camera_alt, color: kClientPrimary),
                              label: const Text('تصوير الفاتورة / الروشتة'),
                              onPressed: () => _pickPhoto(ImageSource.camera),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.photo_library, color: kClientPrimary),
                              label: const Text('من المعرض'),
                              onPressed: () => _pickPhoto(ImageSource.gallery),
                            ),
                          ),
                        ],
                      ),
                      if (_photoB64.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('تم إرفاق صورة الفاتورة بنجاح', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                        ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
                          icon: const Icon(Icons.send),
                          label: Text(_sending ? 'جاري الإرسال...' : 'طلب كابتن المتجر الآن ($selPrice ج)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          onPressed: _sending
                              ? null
                              : () async {
                                  if (_dropCtrl.text.trim().isEmpty || _custPhoneCtrl.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال هاتف وعنوان الزبون')));
                                    return;
                                  }
                                  setState(() => _sending = true);
                                  await ClientHelpers.playClick();
                                  await FirebaseFirestore.instance.collection('orders').add({
                                    'title': 'توصيل $storeName (${_tier == 'near' ? 'قريب' : (_tier == 'mid' ? 'متوسط' : 'بعيد')})',
                                    'serviceType': 'normal',
                                    'isB2B': true,
                                    'storeId': widget.storeId,
                                    'storeName': storeName,
                                    'pickupAddress': storeAddr,
                                    'dropAddress': _dropCtrl.text.trim(),
                                    'clientName': _custNameCtrl.text.trim().isEmpty ? 'عميل $storeName' : _custNameCtrl.text.trim(),
                                    'clientPhone': _custPhoneCtrl.text.trim(),
                                    'details': _notesCtrl.text.trim(),
                                    'clientImage': _photoB64,
                                    'zone': storeZone,
                                    'price': selPrice,
                                    'cashToDriver': selCash,
                                    'driverNetShare': selDriver,
                                    'adminCommission': selPrice - selDriver,
                                    'status': 'pending',
                                    'createdAt': FieldValue.serverTimestamp(),
                                  });
                                  _custNameCtrl.clear();
                                  _custPhoneCtrl.clear();
                                  _dropCtrl.clear();
                                  _notesCtrl.clear();
                                  setState(() {
                                    _photoB64 = '';
                                    _sending = false;
                                  });
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إرسال الطلب لكباتن المتجر الحصريين فوراً')));
                                },
                        ),
                      ),
                    ],
                  )
                : StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance.collection('orders').where('storeId', isEqualTo: widget.storeId).snapshots(),
                    builder: (context, oSnap) {
                      if (!oSnap.hasData) return const Center(child: CircularProgressIndicator());
                      final docs = oSnap.data!.docs;
                      return RefreshIndicator(
                        onRefresh: () async => ClientHelpers.playClick(),
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
                          itemCount: docs.length,
                          itemBuilder: (context, i) {
                            final m = docs[i].data() as Map<String, dynamic>;
                            return Card(
                              child: ListTile(
                                title: Text('${m['title'] ?? ''} — ${m['price'] ?? 0} ج', style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('العميل: ${m['clientPhone'] ?? ''} | العنوان: ${m['dropAddress'] ?? ''}\nالكابتن: ${m['driverName'] ?? 'جاري الإسناد...'}'),
                                trailing: Text(
                                  m['status'] == 'completed' ? 'تم التسليم' : 'جاري',
                                  style: TextStyle(color: m['status'] == 'completed' ? Colors.green : Colors.orange, fontWeight: FontWeight.bold),
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
          bottomNavigationBar: SafeArea(
            child: BottomNavigationBar(
              currentIndex: _tab,
              selectedItemColor: kClientPrimary,
              onTap: (i) {
                ClientHelpers.playClick();
                setState(() => _tab = i);
              },
              items: const [
                BottomNavigationBarItem(icon: Icon(Icons.add_box), label: 'طلب توصيل جديد'),
                BottomNavigationBarItem(icon: Icon(Icons.history), label: 'سجل طلبات المتجر'),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tierCard(String key, String label, double price) {
    final selected = _tier == key;
    return InkWell(
      onTap: () {
        ClientHelpers.playClick();
        setState(() => _tier = key);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? kClientPrimary : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kClientPrimary, width: 1.5),
        ),
        child: Column(
          children: [
            Text(label, style: TextStyle(fontWeight: FontWeight.bold, color: selected ? Colors.white : kClientPrimary)),
            Text('${price.toStringAsFixed(0)} ج', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: selected ? Colors.white : Colors.black87)),
          ],
        ),
      ),
    );
  }
}

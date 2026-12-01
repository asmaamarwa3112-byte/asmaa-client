import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../utils/client_helpers.dart';
import 'map_picker_screen.dart';
import 'orders_history_screen.dart';

class HomeOrderScreen extends StatefulWidget {
  const HomeOrderScreen({super.key});

  @override
  State<HomeOrderScreen> createState() => _HomeOrderScreenState();
}

class _HomeOrderScreenState extends State<HomeOrderScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  String? _selectedZone;
  LatLng _pickupLoc = const LatLng(30.0444, 31.2357);
  LatLng _dropoffLoc = const LatLng(30.0444, 31.2357);
  String _pickupAddress = 'نقطة الاستلام / الركوب';
  String _dropoffAddress = 'وجهة التسليم';
  double _distanceKm = 1.0;
  bool _isMapPicked = false;
  bool _isSubmitting = false;

  final List<Map<String, dynamic>> _defaultCategories = [
    {'title': 'مطاعم', 'icon': Icons.restaurant},
    {'title': 'ماركت', 'icon': Icons.shopping_cart},
    {'title': 'صيدليات', 'icon': Icons.local_pharmacy},
    {'title': 'اطلب أي حاجة', 'icon': Icons.delivery_dining},
    {'title': 'وصلني مشوار', 'icon': Icons.directions_car},
  ];

  @override
  void initState() {
    super.initState();
    _initSavedProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _initSavedProfile() async {
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (data['name'] ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? '').toString();
      if ((data['zone'] ?? '').toString().isNotEmpty) {
        _selectedZone = data['zone'].toString();
      }
    });
  }

  Future<void> _openMap() async {
    await ClientHelpers.playSound();
    final isRide = _selectedCategory == 'وصلني مشوار';
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          isRideCategory: isRide,
          initialPickup: _isMapPicked ? _pickupLoc : null,
          initialDropoff: _isMapPicked ? _dropoffLoc : null,
        ),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _pickupLoc = result['pickup'];
        _dropoffLoc = result['dropoff'];
        _pickupAddress = result['pickupAddress'] ?? _pickupAddress;
        _dropoffAddress = result['dropoffAddress'] ?? _dropoffAddress;
        _distanceKm = (result['distanceKm'] as num).toDouble();
        _isMapPicked = true;
      });
    }
  }

  Future<void> _sendOrder() async {
    await ClientHelpers.playSound();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final details = _detailsCtrl.text.trim();

    if (name.isEmpty || phone.length < 10 || details.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال الاسم ورقم هاتف صحيح وتفاصيل الطلب'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isNotEmpty) {
        await FirebaseFirestore.instance.collection('clients').doc(uid).set({
          'name': name,
          'phone': phone,
          'zone': _selectedZone ?? 'عام',
        }, SetOptions(merge: true));
      }

      final isRide = _selectedCategory == 'وصلني مشوار';
      final deliveryPrice = ClientHelpers.calculateDeliveryFee(_distanceKm, isRide: isRide);
      final adminProfit = ClientHelpers.calculateAdminProfit(_distanceKm, isRide: isRide);
      final captainNet = deliveryPrice - adminProfit;

      await FirebaseFirestore.instance.collection('orders').add({
        'clientId': uid,
        'clientName': name,
        'clientPhone': phone,
        'category': _selectedCategory,
        'orderType': isRide ? 'ride' : 'normal',
        'zone': _selectedZone ?? 'عام',
        'details': details,
        'storeLat': _pickupLoc.latitude,
        'storeLng': _pickupLoc.longitude,
        'pickupAddress': _pickupAddress,
        'clientLat': _dropoffLoc.latitude,
        'clientLng': _dropoffLoc.longitude,
        'dropoffAddress': _dropoffAddress,
        'distanceKm': _distanceKm,
        'estimatedPrice': deliveryPrice,
        'deliveryPrice': deliveryPrice,
        'adminProfit': adminProfit,
        'captainNet': captainNet,
        'invoiceAmount': 0.0,
        'invoiceImageUrl': '',
        'totalWithInvoice': deliveryPrice,
        'paymentMethod': 'نقدي',
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      await ClientHelpers.playNotificationSound(forceTest: true);
      _detailsCtrl.clear();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم إرسال طلبك بنجاح! تكلفة التوصيل: ${deliveryPrice.toStringAsFixed(0)} ج.م'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const OrdersHistoryScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('حدث خطأ أثناء الإرسال: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
  Widget _buildZoneSelector() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('zones').snapshots(),
      builder: (context, snapshot) {
        final List<String> zones = ['القاهرة الكبرى', 'مدينة نصر', 'مصر الجديدة', 'المعادي', 'الجيزة'];
        if (snapshot.hasData) {
          for (var d in snapshot.data!.docs) {
            final map = d.data() as Map<String, dynamic>;
            if (map['name'] != null && !zones.contains(map['name'].toString())) {
              zones.add(map['name'].toString());
            }
          }
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey.shade700),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              dropdownColor: const Color(0xFF1E1E1E),
              style: const TextStyle(color: Colors.white),
              value: zones.contains(_selectedZone) ? _selectedZone : null,
              hint: const Text('اختر منطقتك (الزون)', style: TextStyle(color: Colors.white60)),
              items: zones.map((z) => DropdownMenuItem<String>(value: z, child: Text(z))).toList(),
              onChanged: (val) => setState(() => _selectedZone = val),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRide = _selectedCategory == 'وصلني مشوار';
    final currentFee = ClientHelpers.calculateDeliveryFee(_distanceKm, isRide: isRide);

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('أسماء المصطفى للتوصيل', style: TextStyle(color: Color(0xFFFFB300), fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(ClientHelpers.isSoundEnabled ? Icons.volume_up : Icons.volume_off, color: Colors.amber),
            onPressed: () async {
              await ClientHelpers.toggleSound();
              setState(() {});
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // شريط الأقسام
            SizedBox(
              height: 88,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _defaultCategories.length,
                itemBuilder: (ctx, i) {
                  final cat = _defaultCategories[i];
                  final selected = _selectedCategory == cat['title'];
                  return GestureDetector(
                    onTap: () {
                      ClientHelpers.playSound();
                      setState(() => _selectedCategory = cat['title']);
                    },
                    child: Container(
                      width: 92,
                      margin: const EdgeInsets.only(left: 8),
                      decoration: BoxDecoration(
                        color: selected ? const Color(0xFFFFB300) : const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: selected ? Colors.amber : Colors.grey.shade800),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(cat['icon'], color: selected ? Colors.black : Colors.amber, size: 28),
                          const SizedBox(height: 6),
                          Text(
                            cat['title'],
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: selected ? Colors.black : Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            _buildZoneSelector(),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: _dec('اسم العميل', Icons.person),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              style: const TextStyle(color: Colors.white),
              decoration: _dec('رقم الهاتف (01xxxxxxxxx)', Icons.phone),
            ),
            const SizedBox(height: 12),
            // زر تحديد المسار على الخريطة
            InkWell(
              onTap: _openMap,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _isMapPicked ? Colors.greenAccent : Colors.amber),
                ),
                child: Row(
                  children: [
                    Icon(Icons.map, color: _isMapPicked ? Colors.greenAccent : Colors.amber, size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isMapPicked ? 'تم تحديد المسار ($_distanceKm كم)' : 'اضغط لتحديد المسار على الخريطة',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'تكلفة التوصيل المقدرة: ${currentFee.toStringAsFixed(0)} ج.م',
                            style: const TextStyle(color: Colors.amber, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios, color: Colors.white54, size: 16),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _detailsCtrl,
              maxLines: 3,
              style: const TextStyle(color: Colors.white),
              decoration: _dec(
                isRide ? 'اكتب تفاصيل المشوار أو أي ملاحظات للكابتن...' : 'اكتب طلبك بالتفصيل (اسم المطعم/المحل والأصناف)...',
                Icons.edit_note,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(Icons.receipt_long, color: Colors.amber, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ملاحظة: سيقوم المندوب بتصوير ورفع فاتورة المشتريات وتظهر لك في شاشة متابعة الطلب.',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFB300),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isSubmitting ? null : _sendOrder,
                icon: const Icon(Icons.send, color: Colors.black),
                label: _isSubmitting
                    ? const CircularProgressIndicator(color: Colors.black)
                    : Text(
                        'تأكيد وإرسال الطلب (${currentFee.toStringAsFixed(0)} ج.م)',
                        style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _dec(String label, IconData icon) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: Colors.white70),
    prefixIcon: Icon(icon, color: Colors.amber),
    filled: true,
    fillColor: const Color(0xFF1E1E1E),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
  );
}

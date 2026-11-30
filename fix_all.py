import os
import xml.etree.ElementTree as ET

# 1. إعادة بناء ملف home_order_screen.dart بالكامل من السيرفر بدون أي نقص
home_code = """import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
import 'package:image_picker/image_picker.dart';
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
  final _promoCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  String? _selectedZone;
  LatLng _pickupLoc = const LatLng(30.0444, 31.2357);
  LatLng _dropoffLoc = const LatLng(30.0444, 31.2357);
  double _distanceKm = 1.0;

  int _previousCompletedCount = 0;
  double _promoPercent = 0.0;
  double _promoFixed = 0.0;
  String _promoMessage = '';
  File? _prescriptionImage;
  bool _isSubmitting = false;

  final List<Map<String, dynamic>> _categories = [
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

  Future<void> _initSavedProfile() async {
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = data['name'] ?? '';
      _phoneCtrl.text = data['phone'] ?? '';
      if ((data['zone'] ?? '').isNotEmpty) _selectedZone = data['zone'];
    });
    if (_phoneCtrl.text.isNotEmpty) _refreshPreviousOrdersCount(_phoneCtrl.text);
  }

  Future<void> _refreshPreviousOrdersCount(String phone) async {
    if (phone.trim().isEmpty) return;
    try {
      final isRide = _selectedCategory == 'وصلني مشوار';
      final snap = await FirebaseFirestore.instance
          .collection('orders')
          .where('clientPhone', isEqualTo: phone.trim())
          .where('orderType', isEqualTo: isRide ? 'ride' : 'normal')
          .get();
      final validOrders = snap.docs.where((d) => (d.data()['status'] ?? '') != 'cancelled').length;
      if (mounted) setState(() => _previousCompletedCount = validOrders);
    } catch (_) {}
  }

  Future<void> _openMap() async {
    await ClientHelpers.playSound();
    final isRide = _selectedCategory == 'وصلني مشوار';
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MapPickerScreen(initialCenter: _dropoffLoc, isRide: isRide)),
    );
    if (result != null && mounted) {
      setState(() {
        _pickupLoc = result['pickup'];
        _dropoffLoc = result['dropoff'];
        _distanceKm = result['distanceKm'];
      });
    }
  }

  Future<void> _pickPrescription(ImageSource source) async {
    await ClientHelpers.playSound();
    try {
      final picked = await ImagePicker().pickImage(source: source, imageQuality: 75);
      if (picked != null && mounted) setState(() => _prescriptionImage = File(picked.path));
    } catch (_) {}
  }

  Future<void> _applyPromoCode() async {
    await ClientHelpers.playSound();
    final res = await ClientHelpers.validatePromoCode(_promoCtrl.text);
    if (!mounted) return;
    setState(() {
      _promoPercent = res['valid'] == true ? res['percent'] : 0;
      _promoFixed = res['valid'] == true ? res['fixed'] : 0;
      _promoMessage = res['message'];
    });
  }

  Future<void> _sendOrder() async {
    await ClientHelpers.playSound();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final details = _detailsCtrl.text.trim();
    if (name.isEmpty || phone.isEmpty || details.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل الاسم والهاتف وتفاصيل الطلب'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      await ClientHelpers.saveClientProfile(name: name, phone: phone, zone: _selectedZone);
      await _refreshPreviousOrdersCount(phone);
      final isRide = _selectedCategory == 'وصلني مشوار';
      final fare = ClientHelpers.calculateFare(
        orderType: isRide ? 'ride' : 'normal',
        distanceKm: _distanceKm,
        previousOrdersCount: _previousCompletedCount,
        promoPercent: _promoPercent,
        promoFixed: _promoFixed,
      );
      await FirebaseFirestore.instance.collection('orders').add({
        'clientName': name, 'clientPhone': phone, 'category': _selectedCategory,
        'orderType': isRide ? 'ride' : 'normal', 'zone': _selectedZone ?? 'عام',
        'details': details, 'hasPrescriptionPhoto': _prescriptionImage != null,
        'storeLat': _pickupLoc.latitude, 'storeLng': _pickupLoc.longitude,
        'clientLat': _dropoffLoc.latitude, 'clientLng': _dropoffLoc.longitude,
        'distanceKm': _distanceKm, 'clientPreviousOrders': _previousCompletedCount,
        'promoCodeUsed': _promoCtrl.text.trim().toUpperCase(),
        'estimatedPrice': fare['finalPrice'], 'paymentMethod': 'نقدي',
        'status': 'pending', 'createdAt': FieldValue.serverTimestamp(),
      });
      await ClientHelpers.playSound(isSuccess: true);
      _detailsCtrl.clear();
      setState(() => _prescriptionImage = null);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم الإرسال: ${fare['finalPrice']} ج.م'), backgroundColor: Colors.green));
      Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersHistoryScreen()));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRide = _selectedCategory == 'وصلني مشوار';
    final fare = ClientHelpers.calculateFare(
      orderType: isRide ? 'ride' : 'normal', distanceKm: _distanceKm,
      previousOrdersCount: _previousCompletedCount, promoPercent: _promoPercent, promoFixed: _promoFixed,
    );
    final rem = isRide ? (2 - _previousCompletedCount).clamp(0, 2) : (3 - _previousCompletedCount).clamp(0, 3);
    final banner = isRide ? 'خصم 10% لأول مشوارين - متبقي: $rem' : 'خصم 15% لأول 3 طلبات - متبقي: $rem';

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('أسماء المصطفى'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
        actions: [
          IconButton(icon: const Icon(Icons.map_outlined), onPressed: _openMap),
          IconButton(icon: Icon(ClientHelpers.soundEnabled ? Icons.volume_up : Icons.volume_off), onPressed: () => setState(() => ClientHelpers.soundEnabled = !ClientHelpers.soundEnabled)),
          IconButton(icon: const Icon(Icons.receipt_long), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersHistoryScreen()))),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFE65100), borderRadius: BorderRadius.circular(10)), child: Text(banner, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            const SizedBox(height: 12),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('zones').snapshots(),
              builder: (context, snapshot) {
                final zones = snapshot.data?.docs.map((d) => (d.data() as Map)['name'].toString()).toList() ?? [];
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: const Color(0xFF1E1E1E), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.grey.shade700)),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true, dropdownColor: const Color(0xFF1E1E1E), style: const TextStyle(color: Colors.white),
                      value: zones.contains(_selectedZone) ? _selectedZone : null,
                      hint: const Text('اختر منطقتك', style: TextStyle(color: Colors.white60)),
                      items: zones.map((z) => DropdownMenuItem(value: z, child: Text(z))).toList(),
                      onChanged: (val) => setState(() => _selectedZone = val),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 90,
              child: ListView.builder(
                scrollDirection: Axis.horizontal, itemCount: _categories.length,
                itemBuilder: (context, idx) {
                  final cat = _categories[idx];
                  final sel = _selectedCategory == cat['title'];
                  return GestureDetector(
                    onTap: () { ClientHelpers.playSound(); setState(() => _selectedCategory = cat['title']); _refreshPreviousOrdersCount(_phoneCtrl.text); },
                    child: Container(
                      width: 90, margin: const EdgeInsets.only(left: 8),

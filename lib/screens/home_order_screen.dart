import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import '../utils/client_helpers.dart';
import '../utils/egypt_zones.dart';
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
  final _addressCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  String _selectedVehicleType = 'bike';
  String? _selectedZone;

  LatLng _pickupLoc = const LatLng(30.0444, 31.2357);
  LatLng _dropoffLoc = const LatLng(30.0444, 31.2357);
  String _pickupAddress = 'نقطة الاستلام / الركوب';
  String _dropoffAddress = 'وجهة التسليم';

  double _distanceKm = 1.0;
  double _durationMinutes = 3.0;
  bool _isMapPicked = false;
  bool _isSubmitting = false;
  File? _attachedImage;

  final List<Map<String, dynamic>> _defaultCategories = [
    {'title': 'مطاعم', 'icon': Icons.restaurant},
    {'title': 'ماركت', 'icon': Icons.shopping_cart},
    {'title': 'صيدليات', 'icon': Icons.local_pharmacy},
    {'title': 'اطلب أي حاجة', 'icon': Icons.delivery_dining},
    {'title': 'وصلني مشوار', 'icon': Icons.directions_car},
  ];

  bool get _isRide => _selectedCategory == 'وصلني مشوار';

  @override
  void initState() {
    super.initState();
    _initSavedProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _initSavedProfile() async {
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (data['name'] ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? '').toString();
      _addressCtrl.text = (data['address'] ?? '').toString();
      if ((data['zone'] ?? '').toString().isNotEmpty) {
        _selectedZone = data['zone'].toString();
      }
    });
  }

  Future<void> _capturePhoto() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.camera, imageQuality: 75);
      if (picked != null && mounted) {
        setState(() => _attachedImage = File(picked.path));
      }
    } catch (_) {}
  }

  Future<void> _openMap() async {
    await ClientHelpers.playSound();
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          isRideCategory: _isRide,
          initialPickup: _isMapPicked ? _pickupLoc : null,
          initialDropoff: _isMapPicked ? _dropoffLoc : null,
          initialVehicleType: _selectedVehicleType,
        ),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _pickupLoc = LatLng(result['pickupLat'], result['pickupLng']);
        _dropoffLoc = LatLng(result['dropLat'], result['dropLng']);
        _pickupAddress = result['pickupAddress'] ?? _pickupAddress;
        _dropoffAddress = result['dropAddress'] ?? _dropoffAddress;
        _distanceKm = (result['distanceKm'] as num).toDouble();
        _durationMinutes = ((result['durationMinutes'] ?? 0.0) as num).toDouble();
        if (result['vehicleType'] != null) {
          _selectedVehicleType = result['vehicleType'].toString();
        }
        _isMapPicked = true;
      });
    }
  }

  Future<String?> _validateDriverAvailability() async {
    final snap = await FirebaseFirestore.instance
        .collection('captains')
        .where('isOnline', isEqualTo: true)
        .get();

    for (final doc in snap.docs) {
      final d = doc.data();
      final debt = (d['debtBalance'] ?? d['debt'] ?? 0).toDouble();
      if (debt >= 100.0) continue;

      final lat = (d['lat'] ?? d['latitude']) as num?;
      final lng = (d['lng'] ?? d['longitude']) as num?;
      if (lat == null || lng == null) continue;
      final capLoc = LatLng(lat.toDouble(), lng.toDouble());

      if (_isRide) {
        final vType = (d['vehicleType'] ?? 'bike').toString();
        if (vType != _selectedVehicleType) continue;
        final distToClient = ClientHelpers.calculateApproxRoadDistanceKm(capLoc, _pickupLoc);
        if (distToClient <= 5.0) return doc.id;
      } else {
        final capZone = (d['zone'] ?? '').toString();
        if (capZone != _selectedZone) continue;
        final totalDist = ClientHelpers.calculateApproxRoadDistanceKm(capLoc, _pickupLoc) + _distanceKm;
        if (totalDist <= 10.0) return doc.id;
      }
    }
    return null;
  }
  Future<void> _sendOrder() async {
    await ClientHelpers.playSound();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final address = _addressCtrl.text.trim();
    final details = _detailsCtrl.text.trim();

    if (_selectedZone == null || _selectedZone!.isEmpty) {
      _showMsg('يرجى اختيار الزون / المنطقة أولاً', Colors.red);
      return;
    }
    if (name.isEmpty || phone.length < 10 || address.isEmpty) {
      _showMsg('يرجى إدخال الاسم ورقم الهاتف والعنوان التفصيلي', Colors.red);
      return;
    }
    if (!_isMapPicked) {
      _showMsg('يرجى تثبيت نقطة الانطلاق والوصول على الخريطة أولاً', Colors.red);
      return;
    }
    if (!_isRide && _distanceKm > 10.0) {
      _showMsg('عذراً، المسافة الإجمالية للطلبات داخل الزون لا تتعدى 10 كم', Colors.red);
      return;
    }
    if (!_isRide && details.isEmpty) {
      _showMsg('يرجى كتابة تفاصيل الطلب', Colors.red);
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final availableCaptainId = await _validateDriverAvailability();
      if (availableCaptainId == null) {
        if (mounted) {
          _showMsg(
            _isRide
                ? 'لا يوجد مندوب (${_selectedVehicleType == 'car' ? 'سيارة' : 'موتوسيكل'}) متاح في نطاق 5 كم حالياً'
                : 'لا يوجد مندوب متاح في نفس الزون بمسافة إجمالية أقل من 10 كم حالياً',
            Colors.orange.shade800,
          );
        }
        return;
      }

      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isNotEmpty) {
        await FirebaseFirestore.instance.collection('clients').doc(uid).set({
          'name': name,
          'phone': phone,
          'address': address,
          'zone': _selectedZone,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      String uploadedImageUrl = '';
      if (_attachedImage != null) {
        final ref = FirebaseStorage.instance
            .ref()
            .child('order_attachments/${DateTime.now().millisecondsSinceEpoch}_$uid.jpg');
        await ref.putFile(_attachedImage!);
        uploadedImageUrl = await ref.getDownloadURL();
      }

      final deliveryPrice = ClientHelpers.calculateDeliveryFee(
        _distanceKm,
        isRide: _isRide,
        vehicleType: _selectedVehicleType,
        durationMinutes: _durationMinutes,
      );
      final adminProfit = ClientHelpers.calculateAdminProfit(
        _distanceKm,
        isRide: _isRide,
        vehicleType: _selectedVehicleType,
      );
      final captainNet = double.parse((deliveryPrice - adminProfit).toStringAsFixed(2));

      final orderRef = await FirebaseFirestore.instance.collection('orders').add({
        'clientId': uid,
        'clientName': name,
        'clientPhone': phone,
        'clientAddress': address,
        'category': _selectedCategory,
        'orderType': _isRide ? 'ride' : 'normal',
        'vehicleType': _isRide ? _selectedVehicleType : 'bike',
        'zone': _selectedZone,
        'details': details,
        'storeLat': _pickupLoc.latitude,
        'storeLng': _pickupLoc.longitude,
        'pickupAddress': _pickupAddress,
        'clientLat': _dropoffLoc.latitude,
        'clientLng': _dropoffLoc.longitude,
        'dropoffAddress': _dropoffAddress,
        'distanceKm': _distanceKm,
        'durationMinutes': _durationMinutes,
        'estimatedPrice': deliveryPrice,
        'deliveryPrice': deliveryPrice,
        'captainNet': captainNet,
        'clientAttachmentUrl': uploadedImageUrl,
        'invoiceAmount': 0.0,
        'invoiceImageUrl': '',
        'totalWithInvoice': deliveryPrice,
        'paymentMethod': 'نقدي',
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      await FirebaseFirestore.instance.collection('admin_financials').doc(orderRef.id).set({
        'orderId': orderRef.id,
        'adminProfit': adminProfit,
        'deliveryPrice': deliveryPrice,
        'captainNet': captainNet,
        'orderType': _isRide ? 'ride' : 'normal',
        'vehicleType': _isRide ? _selectedVehicleType : 'bike',
        'zone': _selectedZone,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await ClientHelpers.playNotificationSound(forceTest: true);
      _detailsCtrl.clear();
      setState(() => _attachedImage = null);

      if (!mounted) return;
      _showMsg('تم إرسال طلبك بنجاح! التكلفة: ${deliveryPrice.toStringAsFixed(0)} ج.م', Colors.green);
      Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersHistoryScreen()));
    } catch (e) {
      if (mounted) _showMsg('حدث خطأ أثناء الإرسال: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showMsg(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
  }

  Widget _buildZoneSelector() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('zones').snapshots(),
      builder: (context, snapshot) {
        final List<String> adminZones = [];
        if (snapshot.hasData) {
          for (final doc in snapshot.data!.docs) {
            final map = doc.data() as Map<String, dynamic>;
            if (map['name'] != null) adminZones.add(map['name'].toString());
          }
        }
        final zones = EgyptZones.mergeWithAdminZones(adminZones);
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
              hint: const Text('اختر منطقتك / الزون في مصر', style: TextStyle(color: Colors.white60)),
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
    final currentFee = ClientHelpers.calculateDeliveryFee(
      _distanceKm,
      isRide: _isRide,
      vehicleType: _selectedVehicleType,
      durationMinutes: _durationMinutes,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('أسماء المصطفى للتوصيل', style: TextStyle(color: Color(0xFFFFFB300))),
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
                        color: selected ? const Color(0xFFFFFB300) : const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: selected ? Colors.amber : Colors.grey.shade800),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(cat['icon'], color: selected ? Colors.black : Colors.amber),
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
            if (_isRide) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _selectedVehicleType == 'bike' ? Colors.amber : const Color(0xFF1E1E1E),
                        foregroundColor: _selectedVehicleType == 'bike' ? Colors.black : Colors.white,
                      ),
                      onPressed: () => setState(() => _selectedVehicleType = 'bike'),
                      icon: const Icon(Icons.motorcycle),
                      label: const Text('موتوسيكل (من 35 ج)'),

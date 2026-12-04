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
  final _streetCtrl = TextEditingController();
  final _buildingCtrl = TextEditingController();
  final _floorCtrl = TextEditingController();
  final _aptCtrl = TextEditingController();
  final _landmarkCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  String _selectedVehicleType = 'bike';
  String? _selectedZone;
  String? _selectedStoreId;
  String? _selectedStoreName;

  LatLng _pickupLoc = const LatLng(30.0444, 31.2357);
  LatLng _dropoffLoc = const LatLng(30.0444, 31.2357);
  String _pickupAddress = 'نقطة الاستلام / الركوب';
  String _dropoffAddress = 'وجهة التسليم';

  double _distanceKm = 1.0;
  double _durationMinutes = 3.0;
  bool _isMapPicked = false;
  bool _isSubmitting = false;
  File? _attachedImage;

  static const Color _brandColor = Color(0xFF8E1C58);

  final List<Map<String, dynamic>> _categories = [
    {'title': 'مطاعم', 'sub': 'قائمة المطاعم', 'icon': Icons.restaurant},
    {'title': 'سوبرماركت', 'sub': 'مقاضي البيت', 'icon': Icons.shopping_cart},
    {'title': 'صيدليات', 'sub': 'أدوية وروشتات', 'icon': Icons.local_pharmacy},
    {'title': 'مساعد شخصي', 'sub': 'اطلب أي حاجة', 'icon': Icons.delivery_dining},
    {'title': 'وصلني مشوار', 'sub': 'موتوسيكل أو سيارة', 'icon': Icons.directions_car},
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
    _streetCtrl.dispose();
    _buildingCtrl.dispose();
    _floorCtrl.dispose();
    _aptCtrl.dispose();
    _landmarkCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _initSavedProfile() async {
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (data['name'] ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? '').toString();
      _streetCtrl.text = (data['street'] ?? data['address'] ?? '').toString();
      _buildingCtrl.text = (data['building'] ?? '').toString();
      _floorCtrl.text = (data['floor'] ?? '').toString();
      _aptCtrl.text = (data['apt'] ?? '').toString();
      _landmarkCtrl.text = (data['landmark'] ?? '').toString();
      if ((data['zone'] ?? '').toString().isNotEmpty) {
        _selectedZone = data['zone'].toString();
      }
    });
  }

  String _composeFullAddress() {
    final parts = <String>[
      if (_streetCtrl.text.trim().isNotEmpty) 'شارع ${_streetCtrl.text.trim()}',
      if (_buildingCtrl.text.trim().isNotEmpty) 'عمارة ${_buildingCtrl.text.trim()}',
      if (_floorCtrl.text.trim().isNotEmpty) 'دور ${_floorCtrl.text.trim()}',
      if (_aptCtrl.text.trim().isNotEmpty) 'شقة ${_aptCtrl.text.trim()}',
      if (_landmarkCtrl.text.trim().isNotEmpty) 'بجوار ${_landmarkCtrl.text.trim()}',
    ];
    return parts.join(' - ');
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 75);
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
          initialPickup: (_isMapPicked || _selectedStoreId != null) ? _pickupLoc : null,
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
    final fullAddress = _composeFullAddress();
    final details = _detailsCtrl.text.trim();

    if (_selectedZone == null || _selectedZone!.isEmpty) {
      _showMsg('يرجى اختيار الزون / المنطقة أولاً', Colors.red);
      return;
    }
    if (name.isEmpty || phone.length < 10) {
      _showMsg('يرجى إدخال الاسم ورقم الهاتف الصحيح', Colors.red);
      return;
    }
    if (_streetCtrl.text.trim().isEmpty || _buildingCtrl.text.trim().isEmpty) {
      _showMsg('يرجى إدخال اسم الشارع ورقم العمارة بالتفصيل', Colors.red);
      return;
    }
    if (!_isMapPicked) {
      _showMsg('يرجى تثبيت المسار على الخريطة أولاً', Colors.red);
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
          'address': fullAddress,
          'street': _streetCtrl.text.trim(),
          'building': _buildingCtrl.text.trim(),
          'floor': _floorCtrl.text.trim(),
          'apt': _aptCtrl.text.trim(),
          'landmark': _landmarkCtrl.text.trim(),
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
        'clientAddress': fullAddress,
        'street': _streetCtrl.text.trim(),
        'building': _buildingCtrl.text.trim(),
        'floor': _floorCtrl.text.trim(),
        'apt': _aptCtrl.text.trim(),
        'landmark': _landmarkCtrl.text.trim(),
        'category': _selectedCategory,
        'storeId': _selectedStoreId ?? '',
        'storeName': _selectedStoreName ?? '',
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
  Widget _buildZoneHeader() {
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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2))],
          ),
          child: Row(
            children: [
              const Icon(Icons.location_on, color: _brandColor),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: zones.contains(_selectedZone) ? _selectedZone : null,
                    hint: const Text('التوصيل إلى: اختر الزون / المنطقة', style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13)),
                    items: zones.map((z) => DropdownMenuItem<String>(value: z, child: Text('التوصيل إلى: $z', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)))).toList(),
                    onChanged: (val) => setState(() {
                      _selectedZone = val;
                      _selectedStoreId = null;
                      _selectedStoreName = null;
                    }),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAdminStoresList() {
    if (_isRide || _selectedCategory == 'مساعد شخصي') return const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('stores').snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        final docs = snapshot.data!.docs.where((doc) {
          final d = doc.data() as Map<String, dynamic>;
          final cat = (d['category'] ?? 'مطاعم').toString();
          final zone = (d['zone'] ?? '').toString();
          final isActive = d['isActive'] ?? true;
          if (isActive == false) return false;
          if (cat != _selectedCategory) return false;
          if (_selectedZone != null && zone.isNotEmpty && zone != _selectedZone) return false;
          return true;
        }).toList();

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8, top: 4),
              child: Text('اختر من قائمة $_selectedCategory المتاحة:', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87)),
            ),
            SizedBox(
              height: 92,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: docs.length,
                itemBuilder: (ctx, i) {
                  final d = docs[i].data() as Map<String, dynamic>;
                  final id = docs[i].id;
                  final name = (d['name'] ?? 'متجر').toString();
                  final lat = (d['lat'] ?? d['latitude']) as num?;
                  final lng = (d['lng'] ?? d['longitude']) as num?;
                  final isSelected = _selectedStoreId == id;

                  return GestureDetector(
                    onTap: () {
                      ClientHelpers.playSound();
                      setState(() {
                        _selectedStoreId = id;
                        _selectedStoreName = name;
                        if (lat != null && lng != null) {
                          _pickupLoc = LatLng(lat.toDouble(), lng.toDouble());
                          _pickupAddress = name;
                        }
                      });
                      _openMap();
                    },
                    child: Container(
                      width: 120,
                      margin: const EdgeInsets.only(left: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isSelected ? _brandColor.withOpacity(0.1) : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: isSelected ? _brandColor : Colors.grey.shade300, width: 1.5),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.storefront, color: isSelected ? _brandColor : Colors.black54, size: 28),
                          const SizedBox(height: 6),
                          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isSelected ? _brandColor : Colors.black87)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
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
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        title: const Text('أسماء المصطفى', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 19)),
        actions: [
          IconButton(
            icon: Icon(ClientHelpers.isSoundEnabled ? Icons.volume_up : Icons.volume_off, color: _brandColor),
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
            _buildZoneHeader(),
            const SizedBox(height: 14),
            const Text('اكتشف خدماتنا', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _categories.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 2.3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (ctx, i) {
                final cat = _categories[i];
                final selected = _selectedCategory == cat['title'];
                return GestureDetector(
                  onTap: () {
                    ClientHelpers.playSound();
                    setState(() {
                      _selectedCategory = cat['title'];
                      _selectedStoreId = null;
                      _selectedStoreName = null;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: selected ? _brandColor : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))],
                    ),
                    child: Row(
                      children: [
                        Icon(cat['icon'], color: selected ? Colors.white : _brandColor, size: 28),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(cat['title'], style: TextStyle(color: selected ? Colors.white : Colors.black87, fontWeight: FontWeight.bold, fontSize: 13)),
                              Text(cat['sub'], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: selected ? Colors.white70 : Colors.black54, fontSize: 10)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            if (_isRide) ...[
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _selectedVehicleType == 'bike' ? _brandColor : Colors.white,
                        foregroundColor: _selectedVehicleType == 'bike' ? Colors.white : Colors.black87,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => setState(() => _selectedVehicleType = 'bike'),
                      icon: const Icon(Icons.motorcycle),
                      label: const Text('موتوسيكل (من 35 ج)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _selectedVehicleType == 'car' ? _brandColor : Colors.white,
                        foregroundColor: _selectedVehicleType == 'car' ? Colors.white : Colors.black87,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => setState(() => _selectedVehicleType = 'car'),
                      icon: const Icon(Icons.directions_car),
                      label: const Text('سيارة (من 70 ج)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            _buildAdminStoresList(),
            InkWell(
              onTap: _openMap,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _isMapPicked ? Colors.green : _brandColor, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(Icons.map_outlined, color: _isMapPicked ? Colors.green : _brandColor, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isMapPicked ? 'تم تثبيت المسار ($_distanceKm كم)' : 'تحديد نقطة الانطلاق والوصول على الخريطة',
                            style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          Text('التكلفة التقديرية: ${currentFee.toStringAsFixed(0)} ج.م', style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 12)),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios, color: Colors.black45, size: 16),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('بيانات العميل والعنوان بالتفصيل', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87)),
                  const SizedBox(height: 10),
                  TextField(controller: _nameCtrl, decoration: _dec('اسم العميل بالكامل', Icons.person)),
                  const SizedBox(height: 8),
                  TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: _dec('رقم الموبايل (01xxxxxxxxx)', Icons.phone)),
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
                  TextField(controller: _landmarkCtrl, decoration: _dec('علامة مميزة بجوارك (مسجد، صيدلية...)', Icons.pin_drop)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _detailsCtrl,
              maxLines: 3,
              decoration: _dec(_isRide ? 'ملاحظات إضافية للكابتن...' : 'اكتب تفاصيل الطلب أو الأصناف المطلوبة...', Icons.edit_note),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: _brandColor, side: const BorderSide(color: _brandColor), padding: const EdgeInsets.symmetric(vertical: 12)),
                    onPressed: () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('تصوير بالكاميرا'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.black87, side: BorderSide(color: Colors.grey.shade400), padding: const EdgeInsets.symmetric(vertical: 12)),

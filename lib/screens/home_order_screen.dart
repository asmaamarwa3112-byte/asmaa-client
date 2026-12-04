import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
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
  final _promoCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  String _selectedVehicleType = 'bike';
  String? _selectedZone;
  String? _selectedStoreId;
  String? _selectedStoreName;

  String _appliedPromoCode = '';
  double _discountPercent = 0.0;
  double _discountFixed = 0.0;
  bool _checkingPromo = false;

  LatLng _pickupLoc = const LatLng(30.0444, 31.2357);
  LatLng _dropoffLoc = const LatLng(30.0444, 31.2357);
  String _pickupAddress = 'نقطة الاستلام / الركوب';
  String _dropoffAddress = 'وجهة التسليم';

  double _distanceKm = 1.0;
  double _durationMinutes = 3.0;
  bool _isMapPicked = false;
  bool _isSubmitting = false;
  bool _detectingZone = false;
  File? _attachedImage;

  static const Color _brandColor = Color(0xFF8E1C58);

  final List<Map<String, dynamic>> _categories = [
    {'title': 'مطاعم', 'sub': 'قائمة المطاعم', 'badge': 'متاح', 'icon': Icons.restaurant},
    {'title': 'سوبرماركت', 'sub': 'مقاضي البيت', 'badge': '', 'icon': Icons.shopping_cart},
    {'title': 'صيدليات', 'sub': 'أدوية وروشتات', 'badge': '', 'icon': Icons.local_pharmacy},
    {'title': 'مساعد شخصي', 'sub': 'خلص مشاويرك', 'badge': 'سريع', 'icon': Icons.delivery_dining},
    {'title': 'وصلني مشوار', 'sub': 'موتوسيكل أو سيارة', 'badge': 'جديد', 'icon': Icons.directions_car},
  ];

  bool get _isRide => _selectedCategory == 'وصلني مشوار';

  @override
  void initState() {
    super.initState();
    _initSavedProfile();
    _autoDetectClientZone();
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
    _promoCtrl.dispose();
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
      if (_selectedZone == null && (data['zone'] ?? '').toString().isNotEmpty) {
        _selectedZone = data['zone'].toString();
      }
    });
  }

  Future<void> _autoDetectClientZone() async {
    setState(() => _detectingZone = true);
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.medium);
        final api = Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
          'latitude': '${pos.latitude}',
          'longitude': '${pos.longitude}',
          'localityLanguage': 'ar',
        });
        final res = await http.get(api).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = json.decode(res.body);
          final rawText = '${data['locality'] ?? ''} ${data['city'] ?? ''} ${data['principalSubdivision'] ?? ''}';
          final zonesSnap = await FirebaseFirestore.instance.collection('zones').get();
          final adminZones = zonesSnap.docs.map((d) => (d.data()['name'] ?? '').toString()).where((s) => s.isNotEmpty).toList();
          final allZones = EgyptZones.mergeWithAdminZones(adminZones);

          String? matched;
          for (final z in allZones) {
            final cleanZ = z.replaceAll('القاهرة -', '').replaceAll('الجيزة -', '').trim();
            if (rawText.contains(cleanZ) || cleanZ.split(' ').any((w) => w.length > 3 && rawText.contains(w))) {
              matched = z;
              break;
            }
          }
          if (mounted) {
            setState(() {
              _dropoffLoc = LatLng(pos.latitude, pos.longitude);
              if (matched != null) _selectedZone = matched;
            });
          }
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _detectingZone = false);
    }
  }
  Future<void> _applyPromoCode() async {
    final code = _promoCtrl.text.trim().toUpperCase();
    if (code.isEmpty) {
      _showMsg('اكتب كود الخصم أولاً', Colors.orange);
      return;
    }
    setState(() => _checkingPromo = true);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('promo_codes')
          .where('code', isEqualTo: code)
          .limit(1)
          .get();

      if (snap.docs.isEmpty) {
        setState(() {
          _appliedPromoCode = '';
          _discountPercent = 0.0;
          _discountFixed = 0.0;
        });
        _showMsg('كود الخصم غير صحيح أو منتهي الصلاحية', Colors.red);
        return;
      }

      final data = snap.docs.first.data();
      if (data['isActive'] == false) {
        _showMsg('هذا الكود غير مفعل حالياً', Colors.red);
        return;
      }

      setState(() {
        _appliedPromoCode = code;
        _discountPercent = (data['discountPercent'] ?? data['percent'] ?? 0).toDouble();
        _discountFixed = (data['discountFixed'] ?? data['amount'] ?? 0).toDouble();
      });
      await ClientHelpers.playSound();
      _showMsg('تم تفعيل كود الخصم ($code) بنجاح!', Colors.green);
    } catch (e) {
      _showMsg('تعذر التحقق من الكود: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _checkingPromo = false);
    }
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

      final originalPrice = ClientHelpers.calculateDeliveryFee(
        _distanceKm,
        isRide: _isRide,
        vehicleType: _selectedVehicleType,
        durationMinutes: _durationMinutes,
      );
      final finalPrice = ClientHelpers.calculateDeliveryPrice(
        totalDistanceKm: _distanceKm,
        isRide: _isRide,
        vehicleType: _selectedVehicleType,
        durationMinutes: _durationMinutes,
        discountPercent: _discountPercent,
        discountFixed: _discountFixed,
      );
      final adminProfit = ClientHelpers.calculateAdminProfit(
        _distanceKm,
        isRide: _isRide,
        vehicleType: _selectedVehicleType,
      );
      final captainNet = double.parse((finalPrice - adminProfit).clamp(0.0, double.infinity).toStringAsFixed(2));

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
        'promoCode': _appliedPromoCode,
        'originalPrice': originalPrice,
        'storeLat': _pickupLoc.latitude,
        'storeLng': _pickupLoc.longitude,
        'pickupAddress': _pickupAddress,
        'clientLat': _dropoffLoc.latitude,
        'clientLng': _dropoffLoc.longitude,
        'dropoffAddress': _dropoffAddress,
        'distanceKm': _distanceKm,
        'durationMinutes': _durationMinutes,
        'estimatedPrice': finalPrice,
        'deliveryPrice': finalPrice,
        'captainNet': captainNet,
        'clientAttachmentUrl': uploadedImageUrl,
        'invoiceAmount': 0.0,
        'invoiceImageUrl': '',
        'totalWithInvoice': finalPrice,
        'paymentMethod': 'نقدي',
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      await FirebaseFirestore.instance.collection('admin_financials').doc(orderRef.id).set({
        'orderId': orderRef.id,
        'adminProfit': adminProfit,
        'deliveryPrice': finalPrice,
        'originalPrice': originalPrice,
        'promoCode': _appliedPromoCode,
        'captainNet': captainNet,
        'orderType': _isRide ? 'ride' : 'normal',
        'vehicleType': _isRide ? _selectedVehicleType : 'bike',
        'zone': _selectedZone,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await ClientHelpers.playNotificationSound(forceTest: true);
      _detailsCtrl.clear();
      setState(() => _attachedImage = null);

  void _openCategoryStoresSheet(String categoryTitle) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'قائمة $categoryTitle المتاحة',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: _brandColor),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('stores').snapshots(),
                  builder: (context, snapshot) {
                    final docs = (snapshot.data?.docs ?? []).where((doc) {
                      final d = doc.data() as Map<String, dynamic>;
                      final cat = (d['category'] ?? 'مطاعم').toString();
                      final zone = (d['zone'] ?? '').toString();
                      if (d['isActive'] == false) return false;
                      if (cat != categoryTitle) return false;
                      if (_selectedZone != null && zone.isNotEmpty && zone != _selectedZone) return false;
                      return true;
                    }).toList();

                    return ListView(
                      shrinkWrap: true,
                      children: [
                        ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFF6F7F9),
                            child: Icon(Icons.add_location_alt, color: _brandColor),
                          ),
                          title: const Text('تحديد مكان آخر يدوياً على الخريطة', style: TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: const Text('اختر أي نقطة على الخريطة مباشرة'),
                          onTap: () {
                            Navigator.pop(ctx);
                            setState(() {
                              _selectedStoreId = null;
                              _selectedStoreName = null;
                            });
                            _openMap();
                          },
                        ),
                        const Divider(),
                        if (docs.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد متاجر مسجلة في هذا الزون حالياً، يمكنك التحديد من الخريطة أعلاه.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                          ),
                        ...docs.map((doc) {
                          final d = doc.data() as Map<String, dynamic>;
                          final name = (d['name'] ?? 'متجر').toString();
                          final address = (d['address'] ?? _selectedZone ?? '').toString();
                          final lat = (d['lat'] ?? d['latitude']) as num?;
                          final lng = (d['lng'] ?? d['longitude']) as num?;
                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFCE4EC),
                              child: Icon(Icons.storefront, color: _brandColor),
                            ),
                            title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(address),
                            trailing: const Icon(Icons.arrow_forward_ios, size: 15, color: _brandColor),
                            onTap: () {
                              Navigator.pop(ctx);
                              setState(() {
                                _selectedStoreId = doc.id;
                                _selectedStoreName = name;
                                if (lat != null && lng != null) {
                                  _pickupLoc = LatLng(lat.toDouble(), lng.toDouble());
                                  _pickupAddress = name;
                                }
                              });
                              _openMap();
                            },
                          );
                        }),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBreadfastTopBar() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('zones').snapshots(),
      builder: (context, snapshot) {
        final adminZones = (snapshot.data?.docs ?? [])
            .map((doc) => ((doc.data() as Map<String, dynamic>)['name'] ?? '').toString())
            .where((s) => s.isNotEmpty)
            .toList();
        final zones = EgyptZones.mergeWithAdminZones(adminZones);

        return Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('التوصيل إلى', style: TextStyle(fontSize: 12, color: Colors.black54)),
                        if (_detectingZone) ...[
                          const SizedBox(width: 6),
                          const SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: _brandColor)),
                        ],
                      ],
                    ),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isDense: true,
                        isExpanded: true,
                        value: zones.contains(_selectedZone) ? _selectedZone : null,
                        icon: const Icon(Icons.keyboard_arrow_down, color: _brandColor),
                        hint: const Text('جاري تحديد منطقتك...', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 14)),
                        items: zones.map((z) => DropdownMenuItem<String>(value: z, child: Text(z, style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 14)))).toList(),
                        onChanged: (val) => setState(() {
                          _selectedZone = val;
                          _selectedStoreId = null;
                          _selectedStoreName = null;
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.my_location, color: _brandColor),
                tooltip: 'تحديث موقعي تلقائياً',
                onPressed: _autoDetectClientZone,
              ),
              IconButton(
                icon: Icon(ClientHelpers.isSoundEnabled ? Icons.volume_up : Icons.volume_off, color: _brandColor),
                onPressed: () async {
                  await ClientHelpers.toggleSound();
                  setState(() {});
                },
              ),
            ],
          ),
        );
      },
    );
  }
  @override
  Widget build(BuildContext context) {
    final originalFee = ClientHelpers.calculateDeliveryFee(
      _distanceKm,
      isRide: _isRide,
      vehicleType: _selectedVehicleType,
      durationMinutes: _durationMinutes,
    );
    final finalFee = ClientHelpers.calculateDeliveryPrice(
      totalDistanceKm: _distanceKm,
      isRide: _isRide,
      vehicleType: _selectedVehicleType,
      durationMinutes: _durationMinutes,
      discountPercent: _discountPercent,
      discountFixed: _discountFixed,
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      body: SafeArea(
        child: Column(
          children: [
            _buildBreadfastTopBar(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('اكتشف أسماء المصطفى', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _categories.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        childAspectRatio: 2.15,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemBuilder: (ctx, i) {
                        final cat = _categories[i];
                        final title = cat['title'].toString();
                        final badge = cat['badge'].toString();
                        final selected = _selectedCategory == title;
                        return GestureDetector(
                          onTap: () {
                            ClientHelpers.playSound();
                            setState(() {
                              _selectedCategory = title;
                              _selectedStoreId = null;
                              _selectedStoreName = null;
                            });
                            if (title == 'مطاعم' || title == 'سوبرماركت' || title == 'صيدليات') {
                              _openCategoryStoresSheet(title);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: selected ? _brandColor : Colors.transparent, width: 1.8),
                              boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 5, offset: Offset(0, 2))],
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (badge.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          margin: const EdgeInsets.only(bottom: 3),
                                          decoration: BoxDecoration(color: _brandColor, borderRadius: BorderRadius.circular(6)),
                                          child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                                        ),
                                      Text(title, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13)),
                                      Text(cat['sub'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54, fontSize: 10)),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(color: const Color(0xFFFCE4EC), borderRadius: BorderRadius.circular(12)),
                                  child: Icon(cat['icon'], color: _brandColor, size: 24),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    if (_selectedStoreName != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xFFFCE4EC), borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          children: [
                            const Icon(Icons.storefront, color: _brandColor, size: 20),
                            const SizedBox(width: 8),
                            Expanded(child: Text('المتجر المختار: $_selectedStoreName', style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 13))),
                            TextButton(onPressed: () => _openCategoryStoresSheet(_selectedCategory), child: const Text('تغيير', style: TextStyle(color: _brandColor))),
                          ],
                        ),
                      ),
                    ],
                    if (_isRide) ...[
                      const SizedBox(height: 12),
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
                    ],
                    const SizedBox(height: 12),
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
                                  Text(
                                    finalFee < originalFee
                                        ? 'التكلفة بعد الخصم: ${finalFee.toStringAsFixed(0)} ج.م (بدلاً من ${originalFee.toStringAsFixed(0)} ج.م)'
                                        : 'التكلفة التقديرية: ${finalFee.toStringAsFixed(0)} ج.م',
                                    style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 12),
                                ],
                              ),
                            ),
                            const Icon(Icons.arrow_forward_ios, color: Colors.black45, size: 16),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _promoCtrl,
                              style: const TextStyle(color: Colors.black87),
                              decoration: _dec('كود الخصم / العروض (اختياري)', Icons.local_offer),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _brandColor,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _checkingPromo ? null : _applyPromoCode,
                            child: _checkingPromo
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Text('تطبيق', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('بيانات العميل وعنوان التوصيل بالتفصيل', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87)),
                          const SizedBox(height: 10),
                          TextField(controller: _nameCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('اسم العميل بالكامل', Icons.person)),
                          const SizedBox(height: 8),
                          TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, style: const TextStyle(color: Colors.black87), decoration: _dec('رقم الموبايل (01xxxxxxxxx)', Icons.phone)),
                          const SizedBox(height: 8),
                          TextField(controller: _streetCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('اسم الشارع الرئيسي / المنطقة', Icons.add_road)),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: _buildingCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('رقم العمارة', Icons.apartment))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: _floorCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('الدور', Icons.stairs))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: _aptCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('الشقة', Icons.door_front_door))),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(controller: _landmarkCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('علامة مميزة بجوارك (مسجد، صيدلية...)', Icons.pin_drop)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _detailsCtrl,
                      maxLines: 3,
                      style: const TextStyle(color: Colors.black87),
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
                            onPressed: () => _pickImage(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library),
                            label: const Text('من المعرض'),
                          ),
                        ),
                      ],
                    ),
                    if (_attachedImage != null)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('✓ تم إرفاق صورة بنجاح', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandColor,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _isSubmitting ? null : _sendOrder,
                        child: _isSubmitting
                            ? const CircularProgressIndicator(color: Colors.white)
                            : Text(
                                'تأكيد وإرسال الطلب (${finalFee.toStringAsFixed(0)} ج.م)',
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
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
        labelStyle: const TextStyle(fontSize: 12, color: Colors.black54),
        prefixIcon: Icon(icon, color: _brandColor, size: 20),
        filled: true,
        fillColor: const Color(0xFFF6F7F9),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );
}

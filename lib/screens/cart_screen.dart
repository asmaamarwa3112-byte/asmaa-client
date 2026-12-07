import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../utils/client_helpers.dart';
import 'orders_history_screen.dart';

class CartScreen extends StatefulWidget {
  final String clientName;
  final String clientPhone;
  final Map<String, dynamic> selectedAddress;
  final String detectedZone;
  final String category;
  final String storeId;
  final String storeName;
  final bool isRide;
  final String vehicleType;
  final LatLng pickupLoc;
  final LatLng dropoffLoc;
  final String pickupAddress;
  final String dropoffAddress;
  final double distanceKm;
  final double durationMinutes;
  final double approvedPrice;
  final String details;
  final File? attachedImage;

  const CartScreen({
    super.key,
    required this.clientName,
    required this.clientPhone,
    required this.selectedAddress,
    required this.detectedZone,
    required this.category,
    required this.storeId,
    required this.storeName,
    required this.isRide,
    required this.vehicleType,
    required this.pickupLoc,
    required this.dropoffLoc,
    required this.pickupAddress,
    required this.dropoffAddress,
    required this.distanceKm,
    required this.durationMinutes,
    required this.approvedPrice,
    required this.details,
    this.attachedImage,
  });

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  final _promoCtrl = TextEditingController();
  String _appliedPromoCode = '';
  double _discountPercent = 0.0;
  double _discountFixed = 0.0;
  bool _checkingPromo = false;
  bool _isSubmitting = false;

  static const Color _brandColor = Color(0xFF8E1C58);

  @override
  void dispose() {
    _promoCtrl.dispose();
    super.dispose();
  }

  double get _finalPrice {
    double price = widget.approvedPrice;
    if (_discountPercent > 0) {
      price = price * (1 - (_discountPercent / 100));
    }
    if (_discountFixed > 0) {
      price = (price - _discountFixed).clamp(0.0, double.infinity);
    }
    return price.ceilToDouble();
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

      if (snap.docs.isEmpty || snap.docs.first.data()['isActive'] == false) {
        setState(() {
          _appliedPromoCode = '';
          _discountPercent = 0.0;
          _discountFixed = 0.0;
        });
        _showMsg('كود الخصم غير صحيح أو غير مفعل حالياً', Colors.red);
        return;
      }

            final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final cleanPhone = widget.clientPhone.trim().replaceAll(RegExp(r'[^0-9]'), '');
      final usedByUid = uid.isNotEmpty
          ? await FirebaseFirestore.instance
              .collection('promo_usages')
              .where('code', isEqualTo: code)
              .where('uid', isEqualTo: uid)
              .limit(1)
              .get()
          : null;
      final usedByPhone = cleanPhone.isNotEmpty
          ? await FirebaseFirestore.instance
              .collection('promo_usages')
              .where('code', isEqualTo: code)
              .where('phone', isEqualTo: cleanPhone)
              .limit(1)
              .get()
          : null;

      if ((usedByUid != null && usedByUid.docs.isNotEmpty) ||
          (usedByPhone != null && usedByPhone.docs.isNotEmpty)) {
        setState(() {
          _appliedPromoCode = '';
          _discountPercent = 0.0;
          _discountFixed = 0.0;
        });
        _showMsg('عذراً، تم استخدام هذا العرض/الكود مسبقاً لهذا الرقم أو الحساب', Colors.red);
        return;
      }

      final data = snap.docs.first.data();
      setState(() {
        _appliedPromoCode = code;
        _discountPercent = (data['discountPercent'] ?? data['percent'] ?? 0).toDouble();
        _discountFixed = (data['discountFixed'] ?? data['amount'] ?? 0).toDouble();
      });
      await ClientHelpers.playSound();
      _showMsg('تم تطبيق كود الخصم ($code) بنجاح', Colors.green);
      _showMsg('تعذر التحقق من الكود، حاول مرة أخرى', Colors.red);
    } finally {
      if (mounted) setState(() => _checkingPromo = false);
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

            if (widget.isRide || widget.category == 'اشحن أي حاجة') {
        final vType = (d['vehicleType'] ?? 'bike').toString();
        if (widget.isRide && vType != widget.vehicleType) continue;
        if (widget.category == 'مشوار بنوتة' && (d['gender'] ?? 'male').toString() != 'female') continue;
        final distToClient = ClientHelpers.calculateApproxRoadDistanceKm(capLoc, widget.pickupLoc);
        if (distToClient <= 5.0) return doc.id;
      } else {

        final capZone = (d['zone'] ?? '').toString();
        if (widget.detectedZone.isNotEmpty && capZone != widget.detectedZone) continue;
        final totalDist = ClientHelpers.calculateApproxRoadDistanceKm(capLoc, widget.pickupLoc) + widget.distanceKm;
        if (totalDist <= 10.0) return doc.id;
      }
    }
    return null;
  }

  Future<void> _confirmAndSendOrder() async {
    await ClientHelpers.playSound();
    setState(() => _isSubmitting = true);

    try {
      final availableCaptainId = await _validateDriverAvailability();
      if (availableCaptainId == null) {
        if (mounted) {
          _showMsg(
            widget.isRide
                ? 'لا يوجد مندوب (${widget.vehicleType == 'car' ? 'سيارة' : 'موتوسيكل'}) متاح في نطاق 5 كم حالياً'
                : 'لا يوجد مندوب متاح في منطقتك بمسافة إجمالية أقل من 10 كم حالياً',
            Colors.orange.shade800,
          );
        }
        return;
      }

      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final addr = widget.selectedAddress;
      final fullAddress = (addr['fullAddress'] ?? '').toString();

      if (uid.isNotEmpty) {
        await FirebaseFirestore.instance.collection('clients').doc(uid).set({
          'name': widget.clientName,
          'phone': widget.clientPhone,
          'address': fullAddress,
          'zone': widget.detectedZone,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      String uploadedImageUrl = '';
      if (widget.attachedImage != null) {
        final ref = FirebaseStorage.instance
            .ref()
            .child('order_attachments/${DateTime.now().millisecondsSinceEpoch}_$uid.jpg');
        await ref.putFile(widget.attachedImage!);
        uploadedImageUrl = await ref.getDownloadURL();
      }

      final finalPrice = _finalPrice;
      final adminProfit = ClientHelpers.calculateAdminProfit(
        widget.distanceKm,
        isRide: widget.isRide,
        vehicleType: widget.vehicleType,
      );
      final captainNet = double.parse((finalPrice - adminProfit).clamp(0.0, double.infinity).toStringAsFixed(2));

      final orderRef = await FirebaseFirestore.instance.collection('orders').add({
        'clientId': uid,
        'clientName': widget.clientName,
        'clientPhone': widget.clientPhone,
        'clientAddress': fullAddress,
        'addressTitle': addr['title'] ?? 'العنوان',
        'street': addr['street'] ?? '',
        'building': addr['building'] ?? '',
        'floor': addr['floor'] ?? '',
        'apt': addr['apt'] ?? '',
        'landmark': addr['landmark'] ?? '',
        'category': widget.category,
        'femaleOnly': widget.category == 'مشوار بنوتة',
        'storeId': widget.storeId,
        'storeName': widget.storeName,
        'orderType': widget.isRide ? 'ride' : (widget.category == 'اشحن أي حاجة' ? 'shipping' : 'normal'),
        'vehicleType': widget.isRide ? widget.vehicleType : 'bike',
        'zone': widget.detectedZone,
        'details': widget.details,
        'promoCode': _appliedPromoCode,
        'originalPrice': widget.approvedPrice,
        'pickupLat': widget.pickupLoc.latitude,
        'pickupLng': widget.pickupLoc.longitude,
        'storeLat': widget.pickupLoc.latitude,
        'storeLng': widget.pickupLoc.longitude,
        'pickupAddress': widget.pickupAddress,
        'clientLat': widget.dropoffLoc.latitude,
        'clientLng': widget.dropoffLoc.longitude,
        'dropoffAddress': widget.dropoffAddress,
        'distanceKm': widget.distanceKm,
        'durationMinutes': widget.durationMinutes,
        'estimatedPrice': finalPrice,
        'deliveryPrice': finalPrice,
        'adminProfit': adminProfit,
        'captainNet': captainNet,
        'clientAttachmentUrl': uploadedImageUrl,
        'invoiceAmount': 0.0,
        'isInvoiceSubmitted': false,
        'totalWithInvoice': finalPrice,
        'paymentMethod': 'نقدي',
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
      await FirebaseFirestore.instance.collection('admin_financials').doc(orderRef.id).set({
        'orderId': orderRef.id,
        'adminProfit': adminProfit,
        'deliveryPrice': finalPrice,
        'originalPrice': widget.approvedPrice,
        'promoCode': _appliedPromoCode,
        'captainNet': captainNet,
        'orderType': widget.isRide ? 'ride' : (widget.category == 'اشحن أي حاجة' ? 'shipping' : 'normal'),
        'vehicleType': widget.isRide ? widget.vehicleType : 'bike',
        'zone': widget.detectedZone,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (_appliedPromoCode.isNotEmpty) {
        await FirebaseFirestore.instance.collection('promo_usages').add({
          'code': _appliedPromoCode,
          'uid': uid,
          'phone': widget.clientPhone.trim().replaceAll(RegExp(r'[^0-9]'), ''),
          'orderId': orderRef.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      await ClientHelpers.playNotificationSound(forceTest: true);
      if (mounted) {
        _showMsg('تم إرسال طلبك بنجاح! التكلفة المعتمدة: ${finalPrice.toStringAsFixed(0)} ج.م', Colors.green);
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const OrdersHistoryScreen()),
          (route) => route.isFirst,
        );
      }
    } catch (e) {
      if (mounted) _showMsg('حدث خطأ أثناء إرسال الطلب: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _cancelOrderAndClear() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إلغاء الطلب', style: TextStyle(fontWeight: FontWeight.bold, color: _brandColor)),
          content: const Text('هل تريد بالتأكيد إلغاء هذا الطلب ومسح تفاصيله والمسار؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تراجع')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('نعم، إلغاء الطلب', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    if (confirm == true && mounted) {
      await ClientHelpers.playSound();
      if (mounted) Navigator.pop(context, true);
    }
  }

  void _showMsg(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
  }

  @override
  Widget build(BuildContext context) {
    final finalPrice = _finalPrice;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7FB),
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: _brandColor,
          elevation: 0.5,
          title: const Text('سلة الطلب ومراجعة التفاصيل', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 17)),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _card(
                  title: '1. تفاصيل الطلب والأصناف',
                  icon: Icons.shopping_bag_outlined,
                  children: [
                    _row('القسم:', widget.category),
                    if (widget.storeName.isNotEmpty) _row('المتجر / المطعم:', widget.storeName),
                    if (widget.isRide) _row('نوع المركبة:', widget.vehicleType == 'car' ? 'سيارة' : 'موتوسيكل'),
                    if (widget.details.isNotEmpty) ...[
                      const Divider(height: 16),
                      const Text('التفاصيل المطلوبة / الأصناف:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87)),
                      const SizedBox(height: 4),
                      Text(widget.details, style: const TextStyle(color: Colors.black87, fontSize: 13, height: 1.5)),
                    ],
                    if (widget.attachedImage != null) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(widget.attachedImage!, height: 120, width: double.infinity, fit: BoxFit.cover),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                _card(
                  title: '2. بيانات المستلم وعنوان التوصيل',
                  icon: Icons.location_on_outlined,
                  children: [
                    _row('الاسم:', widget.clientName),
                    _row('رقم الموبايل:', widget.clientPhone),
                    _row('العنوان (${widget.selectedAddress['title'] ?? 'العنوان'}):', (widget.selectedAddress['fullAddress'] ?? '').toString()),
                  ],
                ),
                const SizedBox(height: 12),
                _card(
                  title: '3. المسار والتسعيرة المعتمدة',
                  icon: Icons.route_outlined,
                  children: [
                    _row('نقطة الانطلاق:', widget.pickupAddress),
                    _row('نقطة الوصول:', widget.dropoffAddress),
                    _row('المسافة الفعلية:', '${widget.distanceKm} كم'),
                    const Divider(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _promoCtrl,
                            style: const TextStyle(color: Colors.black87),
                            decoration: InputDecoration(
                              hintText: 'أدخل كود الخصم / العروض',
                              hintStyle: const TextStyle(fontSize: 12, color: Colors.black45),
                              filled: true,
                              fillColor: const Color(0xFFF6F7FB),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandColor,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: _checkingPromo ? null : _applyPromoCode,
                          child: _checkingPromo
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                              : const Text('تطبيق', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: const Color(0xFFFFCEEC), borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('الإجمالي النهائي المعتمد:', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 15)),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (finalPrice < widget.approvedPrice)
                                Text(
                                  '${widget.approvedPrice.toStringAsFixed(0)} ج.م',
                                  style: const TextStyle(color: Colors.black45, decoration: TextDecoration.lineThrough, fontSize: 12),
                                ),
                              Text(
                                '${finalPrice.toStringAsFixed(0)} ج.م',
                                style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 20),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 54,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _isSubmitting ? null : _confirmAndSendOrder,
                    icon: const Icon(Icons.check_circle_outline, color: Colors.white, size: 24),
                    label: _isSubmitting
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Text(
                            'اعتماد وإرسال الطلب (${finalPrice.toStringAsFixed(0)} ج.م)',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade400, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _isSubmitting ? null : _cancelOrderAndClear,
                    icon: const Icon(Icons.cancel_outlined, size: 22),
                    label: const Text('إلغاء الطلب ومسح البيانات', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card({required String title, required IconData icon, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 5, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _brandColor, size: 20),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 15)),
            ],
          ),
          const Divider(height: 18),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label ', style: const TextStyle(color: Colors.black54, fontSize: 13, fontWeight: FontWeight.bold)),
          Expanded(child: Text(value, style: const TextStyle(color: Colors.black87, fontSize: 13))),
        ],
      ),
    );
  }
}

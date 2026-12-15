import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/client_helpers.dart';
import 'client_auth_screen.dart';
import 'client_chat_screen.dart';

class StoreB2BScreen extends StatefulWidget {
  final String storeId;
  const StoreB2BScreen({super.key, required this.storeId});

  @override
  State<StoreB2BScreen> createState() => _StoreB2BScreenState();
}

class _StoreB2BScreenState extends State<StoreB2BScreen> {
  static const Color kPrimary = Color(0xFF880E4F);

  final _clientNameCtrl = TextEditingController();
  final _clientPhoneCtrl = TextEditingController();
  final _dropoffCtrl = TextEditingController();
  final _linkCtrl = TextEditingController();
  final _orderPriceCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();

  bool _submitting = false;

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _dispatchB2BOrder(Map<String, dynamic> storeData) async {
    final cName = _clientNameCtrl.text.trim();
    final cPhone = _clientPhoneCtrl.text.trim();
    final addr = _dropoffCtrl.text.trim();
    final double orderVal = double.tryParse(_orderPriceCtrl.text.trim()) ?? 0;

    if (addr.isEmpty) {
      _snack('يرجى كتابة عنوان العميل للتوصيل', isError: true);
      return;
    }

    setState(() => _submitting = true);
    await ClientHelpers.playClick();

    try {
      final double storeLat = ((storeData['lat'] ?? 30.0444) as num).toDouble();
      final double storeLng = ((storeData['lng'] ?? 31.2357) as num).toDouble();

      LatLng? dropLatLng = await ClientHelpers.parseGoogleMapsLink(
        _linkCtrl.text,
        fallbackPlaceName: addr,
      );
      dropLatLng ??= LatLng(storeLat + 0.01, storeLng + 0.01);

      final route = await ClientHelpers.calculateFullTripRoute(
        start: LatLng(storeLat, storeLng),
        end: dropLatLng,
      );
      final double distKm = (route['distanceKm'] ?? 2.0).toDouble();
      final int durMin = (route['durationMinutes'] ?? 10) as int;

      final cfgDoc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('master')
          .get();
      final cfg = cfgDoc.data() ?? {};
      final double base =
          ((cfg['normalBaseFare'] ?? cfg['baseFare'] ?? 20) as num).toDouble();
      final double freeKm = ((cfg['normalFreeKm'] ?? 3) as num).toDouble();
      final double perKm =
          ((cfg['normalPerKm'] ?? cfg['perKmRate'] ?? 3) as num).toDouble();
      final extra = distKm > freeKm ? (distKm - freeKm) : 0.0;
      final double fee = (base + (extra * perKm)).ceilToDouble();

      final String pin = ClientHelpers.generatePin4();

      await FirebaseFirestore.instance.collection('orders').add({
        'clientId': cPhone.isEmpty ? 'B2B_CLIENT' : cPhone,
        'clientName': cName.isEmpty ? 'عميل ${storeData['name'] ?? ''}' : cName,
        'clientPhone': cPhone,
        'serviceType': 'normal',
        'categoryName': (storeData['category'] ?? 'مطاعم').toString(),
        'vehicleType': 'bike',
        'paymentMethod': 'cash',
        'storeId': widget.storeId,
        'storeName': (storeData['name'] ?? '').toString(),
        'isStoreOrder': true,
        'isDedicatedB2B': true,
        'storeStatus': 'ready',
        'details':
            '${_detailsCtrl.text.trim()} ${orderVal > 0 ? '(قيمة الأوردر: ${orderVal.toInt()} ج)' : ''}',
        'pickupAddress':
            (storeData['address'] ?? storeData['name'] ?? '').toString(),
        'pickupLat': storeLat,
        'pickupLng': storeLng,
        'dropoffAddress': addr,
        'dropoffLat': dropLatLng.latitude,
        'dropoffLng': dropLatLng.longitude,
        'distanceKm': distKm,
        'durationMinutes': durMin,
        'deliveryFee': fee,
        'totalPrice': fee + orderVal,
        'deliveryPin': pin,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _clientNameCtrl.clear();
      _clientPhoneCtrl.clear();
      _dropoffCtrl.clear();
      _linkCtrl.clear();
      _orderPriceCtrl.clear();
      _detailsCtrl.clear();
      await ClientHelpers.playAlert();
      _snack('تم طلب المندوب بنجاح! كود التسليم: $pin');
    } catch (_) {
      _snack('حدث خطأ أثناء إرسال الطلب', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _clientNameCtrl.dispose();
    _clientPhoneCtrl.dispose();
    _dropoffCtrl.dispose();
    _linkCtrl.dispose();
    _orderPriceCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('stores')
            .doc(widget.storeId)
            .snapshots(),
        builder: (context, storeSnap) {
          final storeData =
              (storeSnap.data?.data() as Map<String, dynamic>?) ?? {};
          final String storeName =
              (storeData['name'] ?? 'متجر شريك - أسماء المصطفى').toString();

          return Scaffold(
            backgroundColor: const Color(0xFFFDF8FA),
            appBar: AppBar(
              backgroundColor: kPrimary,
              foregroundColor: Colors.white,
              title: Text(
                storeName,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.support_agent),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ClientChatScreen(
                          chatDocPath:
                              'store_support/${widget.storeId}/messages',
                          title: 'دعم المتاجر - إدارة أسماء المصطفى',
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.logout),
                  onPressed: () async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.clear();
                    if (mounted) {
                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ClientAuthScreen()),
                        (_) => false,
                      );
                    }
                  },
                ),
              ],
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('orders')
                        .where('storeId', isEqualTo: widget.storeId)
                        .where('storeStatus', isEqualTo: 'preparing')
                        .snapshots(),
                    builder: (context, incSnap) {
                      final incDocs = incSnap.data?.docs ?? [];
                      if (incDocs.isEmpty) return const SizedBox.shrink();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade100,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.amber.shade600),
                            ),
                            child: Text(
                              'طلبات واردة من تطبيق العميل (${incDocs.length}) - يرجى التجهيز:',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: kPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...incDocs.map((d) {
                            final o = d.data() as Map<String, dynamic>;
                            return Card(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'العميل: ${o['clientName'] ?? ''} (${o['clientPhone'] ?? ''})',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                    Text('الطلبات: ${o['details'] ?? ''}'),
                                    Text(
                                        'العنوان: ${o['dropoffAddress'] ?? ''}'),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              Colors.green.shade700,
                                          foregroundColor: Colors.white,
                                        ),
                                        icon: const Icon(Icons.check_circle),
                                        label: const Text(
                                          'تم التجهيز (استدعاء مندوب المتجر الآن)',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold),
                                        ),
                                        onPressed: () async {
                                          await d.reference.update({
                                            'storeStatus': 'ready',
                                          });
                                          await ClientHelpers.playAlert();
                                          _snack(
                                              'تم إرسال إشعار لمندوب المتجر للاستلام فوراً!');
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                          const Divider(height: 24),
                        ],
                      );
                    },
                  ),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(color: Colors.black12, blurRadius: 4)
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'طلب مندوب لتوصيل أوردر جديد (B2B)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: kPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _clientNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'اسم العميل',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _clientPhoneCtrl,
                          keyboardType: TextInputType.phone,
                          maxLength: 11,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: const InputDecoration(
                            labelText: 'رقم هاتف العميل',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _dropoffCtrl,
                          decoration: const InputDecoration(
                            labelText: 'عنوان التوصيل بالتفصيل',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _linkCtrl,
                          decoration: const InputDecoration(
                            labelText: 'رابط موقع العميل من خرائط جوجل (اختياري)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                         Row(
                          children: [
                            Expanded(
                              flex: 1,
                              child: TextField(
                                controller: _orderPriceCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'قيمة الفاتورة (ج)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            

                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _detailsCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'ملاحظات للمندوب',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kPrimary,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.delivery_dining),
                            label: _submitting
                                ? const CircularProgressIndicator(
                                    color: Colors.white)
                                : const Text(
                                    'إرسال الأوردر لمندوب المتجر الآن',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                            onPressed: _submitting
                                ? null
                                : () => _dispatchB2BOrder(storeData),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'الأوردرات الجارية مع المناديب:',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: kPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('orders')
                        .where('storeId', isEqualTo: widget.storeId)
                        .where('status', whereIn: [
                      'pending',
                      'accepted',
                      'arrived_store',
                      'in_progress',
                      'arrived_client'
                    ]).snapshots(),
                    builder: (context, activeSnap) {
                      final list = activeSnap.data?.docs ?? [];
                      if (list.isEmpty) {
                        return const Text('لا توجد أوردرات نشطة حالياً');
                      }
                      return Column(
                        children: list.map((d) {
                          final o = d.data() as Map<String, dynamic>;
                          return Card(
                            child: ListTile(
                              title: Text(
                                '${o['clientName'] ?? ''} - كود: ${o['deliveryPin'] ?? ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(
                                'الحالة: ${o['status']} | الكابتن: ${o['driverName'] ?? 'في انتظار قبول المندوب'}',
                              ),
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
        },
      ),
    );
  }
}

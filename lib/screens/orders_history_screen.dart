import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../utils/client_helpers.dart';

class OrdersHistoryScreen extends StatefulWidget {
  const OrdersHistoryScreen({super.key});

  @override
  State<OrdersHistoryScreen> createState() => _OrdersHistoryScreenState();
}

class _OrdersHistoryScreenState extends State<OrdersHistoryScreen> {
  String _clientPhone = '';
  bool _loading = true;
  static const Color _brandColor = Color(0xFF880E4F);

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    final profile = await ClientHelpers.loadClientProfile();
    if (mounted) {
      setState(() {
        _clientPhone = (profile['phone'] ?? '').toString();
        _loading = false;
      });
    }
  }

  String _statusText(String status) {
    switch (status) {
      case 'pending':
        return 'قيد البحث عن مندوب';
      case 'accepted':
        return 'تم قبول الطلب - الكابتن في الطريق';
      case 'arrived_store':
        return 'الكابتن وصل لنقطة الاستلام';
      case 'picked_up':
        return 'تم الاستلام وجاري التوصيل إليك';
      case 'arrived_client':
        return 'الكابتن وصل لموقعك الآن';
      case 'delivered':
      case 'completed':
        return 'تم التسليم بنجاح';
      case 'cancelled':
        return 'ملغي';
      default:
        return status;
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'pending':
        return Colors.orange.shade800;
      case 'accepted':
      case 'arrived_store':
        return Colors.blue.shade700;
      case 'picked_up':
      case 'arrived_client':
        return _brandColor;
      case 'delivered':
      case 'completed':
        return Colors.green.shade700;
      case 'cancelled':
        return Colors.red.shade700;
      default:
        return Colors.grey;
    }
  }

  bool _isActiveStatus(String status) {
    return status == 'accepted' ||
        status == 'arrived_store' ||
        status == 'picked_up' ||
        status == 'arrived_client';
  }

  Future<void> _showRatingDialog(DocumentSnapshot doc, Map<String, dynamic> d) async {
    double driverStars = 5.0;
    double storeStars = 5.0;
    final commentCtrl = TextEditingController();
    final hasStore = (d['storeId'] ?? '').toString().isNotEmpty;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تقييم الخدمة والكابتن',
                style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('تقييم الكابتن:'),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) {
                      return IconButton(
                        icon: Icon(
                          i < driverStars ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                          size: 32,
                        ),
                        onPressed: () => setS(() => driverStars = (i + 1).toDouble()),
                      );
                    }),
                  ),
                  if (hasStore) ...[
                    const SizedBox(height: 8),
                    const Text('تقييم المتجر:'),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (i) {
                        return IconButton(
                          icon: Icon(
                            i < storeStars ? Icons.star : Icons.star_border,
                            color: Colors.amber,
                            size: 32,
                          ),
                          onPressed: () => setS(() => storeStars = (i + 1).toDouble()),
                        );
                      }),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: commentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظات إضافية (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('لاحقاً'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: _brandColor, foregroundColor: Colors.white),
                onPressed: () async {
                  await doc.reference.update({
                    'clientRated': true,
                    'clientDriverRating': driverStars,
                    if (hasStore) 'clientStoreRating': storeStars,
                    'clientRatingComment': commentCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('إرسال التقييم'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF8F9FA),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0.5,
          title: const Text(
            'سجل طلباتي والتتبع المباشر',
            style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: _brandColor))
            : _clientPhone.isEmpty
                ? const Center(
                    child: Text(
                      'يرجى تسجيل الدخول لعرض طلباتك',
                      style: TextStyle(color: Colors.black54, fontSize: 15),
                    ),
                  )
                : StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('orders')
                        .where('clientPhone', isEqualTo: _clientPhone)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                            child: CircularProgressIndicator(color: _brandColor));
                      }
                      final docs = snapshot.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return const Center(
                          child: Text(
                            'لا توجد طلبات مسجلة حتى الآن',
                            style: TextStyle(color: Colors.black54, fontSize: 16),
                          ),
                        );
                      }

                      final sorted = docs.toList()
                        ..sort((a, b) {
                          final t1 = (a.data() as Map<String, dynamic>)['createdAt'] as Timestamp?;
                          final t2 = (b.data() as Map<String, dynamic>)['createdAt'] as Timestamp?;
                          if (t1 == null || t2 == null) return 0;
                          return t2.compareTo(t1);
                        });

                      return ListView.builder(
                        padding: const EdgeInsets.all(14),
                        itemCount: sorted.length,
                        itemBuilder: (context, index) {
                          final doc = sorted[index];
                          final d = doc.data() as Map<String, dynamic>;
                          final status = (d['status'] ?? 'pending').toString();
                          final driverPhone = (d['captainPhone'] ?? d['driverPhone'] ?? '').toString();
                          final driverName = (d['captainName'] ?? d['driverName'] ?? '').toString();
                          final price = d['totalPrice'] ?? d['totalWithInvoice'] ?? d['deliveryPrice'] ?? d['finalPrice'] ?? d['price'] ?? 0;
                          final deliveryPin = (d['deliveryPin'] ?? '').toString().trim();

                          final double? dLat = double.tryParse((d['driverLat'] ?? d['captainLat'] ?? '').toString());
                          final double? dLng = double.tryParse((d['driverLng'] ?? d['captainLng'] ?? '').toString());
                          final double? dropLat = double.tryParse((d['dropoffLat'] ?? d['destLat'] ?? d['pickupLat'] ?? '').toString());
                          final double? dropLng = double.tryParse((d['dropoffLng'] ?? d['destLng'] ?? d['pickupLng'] ?? '').toString());

                          final bool isActive = _isActiveStatus(status);
                          final bool hasLiveCoords = dLat != null && dLng != null && (dLat != 0 || dLng != 0);

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: isActive ? Border.all(color: _brandColor, width: 1.5) : null,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black12,
                                  blurRadius: 5,
                                  offset: const Offset(0, 2)),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color:
                                          _statusColor(status).withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      _statusText(status),
                                      style: TextStyle(
                                          color: _statusColor(status),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12),
                                    ),
                                  ),
                                  Text(
                                    '$price ج.م',
                                    style: const TextStyle(
                                        color: _brandColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'القسم: ${d['category'] ?? d['orderType'] ?? 'توصيل'}',
                                style: const TextStyle(
                                    color: Colors.black87,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14),
                              ),
                              if ((d['details'] ?? '').toString().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'التفاصيل: ${d['details']}',
                                    style: const TextStyle(
                                        color: Colors.black54, fontSize: 13),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              Text(
                                'من: ${d['pickupAddress'] ?? ''}',
                                style: const TextStyle(
                                    color: Colors.black87, fontSize: 13),
                              ),
                              Text(
                                'إلى: ${d['dropoffAddress'] ?? d['clientAddress'] ?? ''}',
                                style: const TextStyle(
                                    color: Colors.black87, fontSize: 13),
                              ),

                              // خريطة التتبع المباشر للكابتن (مثل إن درايف)
                              if (isActive && hasLiveCoords) ...[
                                const SizedBox(height: 10),
                                Container(
                                  height: 210,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                        color: Colors.grey.shade300),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: FlutterMap(
                                      options: MapOptions(
                                        initialCenter: LatLng(dLat, dLng),
                                        initialZoom: 15.0,
                                      ),
                                      children: [
                                        TileLayer(
                                          urlTemplate: 'https://'
                                              'server.arcgisonline'
                                              '.com/ArcGIS/rest/services/'
                                              'World_Street_Map/MapServer/'
                                              'tile/{z}/{y}/{x}',
                                          userAgentPackageName:
                                              'com.asmaa.client',
                                        ),
                                        MarkerLayer(
                                          markers: [
                                            Marker(
                                              point: LatLng(dLat, dLng),
                                              width: 50,
                                              height: 50,
                                              child: const Icon(
                                                Icons.delivery_dining,
                                                color: _brandColor,
                                                size: 38,
                                              ),
                                            ),
                                            if (dropLat != null &&
                                                dropLng != null &&
                                                (dropLat != 0 || dropLng != 0))
                                              Marker(
                                                point: LatLng(dropLat, dropLng),
                                                width: 45,
                                                height: 45,
                                                child: const Icon(
                                                  Icons.location_pin,
                                                  color: Colors.red,
                                                  size: 38,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],

                              // كود التسليم السري و QR Code للعميل
                              if (isActive && deliveryPin.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color: Colors.amber.shade400),
                                  ),
                                  child: Row(
                                    children: [
                                      QrImageView(
                                        data: deliveryPin,
                                        version: QrVersions.auto,
                                        size: 64,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'كود تأكيد الاستلام الآمن:',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12),
                                            ),
                                            Text(
                                              deliveryPin,
                                              style: const TextStyle(
                                                color: _brandColor,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 20,
                                                letterSpacing: 3,
                                              ),
                                            ),
                                            const Text(
                                              'أعطِ الكود للكابتن عند الاستلام فقط',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.black54),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              if (driverName.isNotEmpty) ...[
                                const Divider(height: 18),
                                Row(
                                  children: [
                                    const Icon(Icons.delivery_dining,
                                        color: _brandColor, size: 22),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'الكابتن: $driverName',
                                        style: const TextStyle(
                                            color: Colors.black87,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    if (driverPhone.isNotEmpty)
                                      IconButton(
                                        icon: const Icon(Icons.phone,
                                            color: Colors.green),
                                        onPressed: () =>
                                            ClientHelpers.callPhone(
                                                driverPhone),
                                      ),
                                  ],
                                ),
                              ],

                              if ((status == 'completed' ||
                                      status == 'delivered') &&
                                  d['clientRated'] != true) ...[
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: _brandColor,
                                      side:
                                          const BorderSide(color: _brandColor),
                                    ),
                                    icon: const Icon(Icons.star_rate,
                                        color: Colors.amber),
                                    label: const Text('تقييم الكابتن والخدمة'),
                                    onPressed: () => _showRatingDialog(doc, d),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
      ),
    );
  }
}

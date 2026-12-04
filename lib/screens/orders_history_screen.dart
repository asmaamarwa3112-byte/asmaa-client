import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../utils/client_helpers.dart';

class OrdersHistoryScreen extends StatefulWidget {
  const OrdersHistoryScreen({super.key});

  @override
  State<OrdersHistoryScreen> createState() => _OrdersHistoryScreenState();
}

class _OrdersHistoryScreenState extends State<OrdersHistoryScreen> {
  String _clientPhone = '';
  bool _loading = true;
  static const Color _brandColor = Color(0xFF8E1C58);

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
        return 'تم قبول الطلب';
      case 'picked_up':
        return 'جاري التوصيل إليك';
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
        return Colors.blue.shade700;
      case 'picked_up':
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0.5,
          title: const Text(
            'سجل طلباتي والتتبع',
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
                        return const Center(child: CircularProgressIndicator(color: _brandColor));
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
                          final d = sorted[index].data() as Map<String, dynamic>;
                          final status = (d['status'] ?? 'pending').toString();
                          final driverPhone = (d['captainPhone'] ?? d['driverPhone'] ?? '').toString();
                          final driverName = (d['captainName'] ?? d['driverName'] ?? '').toString();
                          final price = d['totalWithInvoice'] ?? d['deliveryPrice'] ?? d['finalPrice'] ?? d['price'] ?? 0;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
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
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: _statusColor(status).withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        _statusText(status),
                                        style: TextStyle(color: _statusColor(status), fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                                    ),
                                    Text(
                                      '$price ج.م',
                                      style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 17),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'القسم: ${d['category'] ?? d['orderType'] ?? 'توصيل'}',
                                  style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                if ((d['details'] ?? '').toString().isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text('التفاصيل: ${d['details']}', style: const TextStyle(color: Colors.black87, fontSize: 13)),
                                  ),
                                const SizedBox(height: 6),
                                Text('من: ${d['pickupAddress'] ?? ''}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                                Text('إلى: ${d['dropoffAddress'] ?? d['clientAddress'] ?? ''}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                                if (driverName.isNotEmpty) ...[
                                  const Divider(height: 18),
                                  Row(
                                    children: [
                                      const Icon(Icons.delivery_dining, color: _brandColor, size: 22),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text('المندوب: $driverName', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13)),
                                      ),
                                      if (driverPhone.isNotEmpty)
                                        IconButton(
                                          icon: const Icon(Icons.phone, color: Colors.green),
                                          onPressed: () => ClientHelpers.callPhone(driverPhone),
                                        ),
                                      IconButton(
                                        icon: const Icon(Icons.map_outlined, color: _brandColor),
                                        onPressed: () {
                                          final lat = d['captainLat'] ?? d['dropLat'] ?? d['pickupLat'];
                                          final lng = d['captainLng'] ?? d['dropLng'] ?? d['pickupLng'];
                                          if (lat != null && lng != null) {
                                            ClientHelpers.openExternalMap((lat as num).toDouble(), (lng as num).toDouble());
                                          }
                                        },
                                      ),
                                    ],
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

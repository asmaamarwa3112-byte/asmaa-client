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

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    final profile = await ClientHelpers.loadClientProfile();
    if (mounted) {
      setState(() {
        _clientPhone = profile['phone'] ?? '';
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
        return Colors.orange;
      case 'accepted':
        return Colors.blue;
      case 'picked_up':
        return Colors.purpleAccent;
      case 'delivered':
        return Colors.green;
      case 'cancelled':
        return Colors.redAccent;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1B5E20),
          title: const Text('سجل طلباتي والتتبع', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: Colors.amber))
            : _clientPhone.isEmpty
                ? const Center(
                    child: Text('يرجى تسجيل الدخول لعرض طلباتك', style: TextStyle(color: Colors.white70)),
                  )
                : StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('orders')
                        .where('clientPhone', isEqualTo: _clientPhone)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator(color: Colors.amber));
                      }
                      final docs = snapshot.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return const Center(
                          child: Text('لا توجد طلبات مسجلة حتى الآن', style: TextStyle(color: Colors.white70, fontSize: 16)),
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
                        padding: const EdgeInsets.all(12),
                        itemCount: sorted.length,
                        itemBuilder: (context, index) {
                          final d = sorted[index].data() as Map<String, dynamic>;
                          final status = (d['status'] ?? 'pending').toString();
                          final driverPhone = (d['driverPhone'] ?? '').toString();
                          final driverName = (d['driverName'] ?? '').toString();
                          final price = d['finalPrice'] ?? d['price'] ?? 0;

                          return Card(
                            color: const Color(0xFF1E1E1E),
                            margin: const EdgeInsets.only(bottom: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: _statusColor(status).withOpacity(0.2),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: _statusColor(status)),
                                        ),
                                        child: Text(
                                          _statusText(status),
                                          style: TextStyle(color: _statusColor(status), fontWeight: FontWeight.bold, fontSize: 12),
                                        ),
                                      ),
                                      Text(
                                        '$price ج.م',
                                        style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 16),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text('النوع: ${d['orderType'] ?? 'توصيل'}', style: const TextStyle(color: Colors.white70)),
                                  if ((d['details'] ?? '').toString().isNotEmpty)
                                    Text('التفاصيل: ${d['details']}', style: const TextStyle(color: Colors.white)),
                                  const SizedBox(height: 6),
                                  Text('من: ${d['pickupAddress'] ?? ''}', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                                  Text('إلى: ${d['dropAddress'] ?? ''}', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                                  if (driverName.isNotEmpty) ...[
                                    const Divider(color: Colors.white24),
                                    Row(
                                      children: [
                                        const Icon(Icons.delivery_dining, color: Colors.amber, size: 20),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text('الكابتن: $driverName', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                        ),
                                        if (driverPhone.isNotEmpty)
                                          IconButton(
                                            icon: const Icon(Icons.phone, color: Colors.greenAccent),
                                            onPressed: () => ClientHelpers.callPhone(driverPhone),
                                          ),
                                        IconButton(
                                          icon: const Icon(Icons.map, color: Colors.green),
                                          onPressed: () {
                                            final lat = d['dropLat'] ?? d['pickupLat'];
                                            final lng = d['dropLng'] ?? d['pickupLng'];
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

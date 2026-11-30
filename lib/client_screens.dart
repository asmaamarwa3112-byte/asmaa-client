import 'dart:math';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'main.dart';
import 'client_ride.dart';

const List<String> allCairoZones = [
  "المقطم",
  "مدينة نصر",
  "مصر الجديدة",
  "التجمع الخامس",
  "الشروق",
  "العبور",
  "مدينتي",
  "الرحاب",
  "المعادي",
  "شبرا الخيمة",
  "الجيزة",
  "6 أكتوبر"
];

class PricingEngine {
  static double distanceKm(double lat1, double lon1, double lat2, double lon2) {
    double meters = Geolocator.distanceBetween(lat1, lon1, lat2, lon2);
    return meters / 1000.0;
  }

  // تسعيرة الطلبات: 40ج أساسي + 3ج لأي كيلو إضافي حتى لو 100 متر
  static double calcOrderPrice(double totalKm, bool hasDiscount) {
    int extraKm = totalKm > 1.0 ? (totalKm - 1.0).ceil() : 0;
    double raw = 40.0 + (extraKm * 3.0);
    return hasDiscount ? (raw * 0.85) : raw;
  }

  // تسعيرة وصلني مشوار: 25ج لأول 3 كيلو + 5ج لكل كيلو بعد الثالث (وأي كسر يُجبر لأعلى)
  static double calcRidePrice(double totalKm, bool hasDiscount) {
    int extraKm = totalKm > 3.0 ? (totalKm - 3.0).ceil() : 0;
    double raw = 25.0 + (extraKm * 5.0);
    return hasDiscount ? (raw * 0.85) : raw;
  }
}

class ClientHomeScreen extends StatefulWidget {
  final String uid;
  const ClientHomeScreen({super.key, required this.uid});
  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen> {
  String _zone = "المقطم";
  String _cat = "مطاعم";

  Future<void> _openGoogleMaps() async {
    AppHelper.playClick();
    final url = Uri.parse('https://google.com');
    if (await canLaunchUrl(url)) await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(widget.uid).snapshots(),
      builder: (context, userSnap) {
        if (!userSnap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        var u = userSnap.data!.data() as Map<String, dynamic>;
        int count = u['ordersCount'] ?? 0;
        bool discount = count < 3;

        return Scaffold(
          appBar: AppBar(
            title: const Text("أسماء المصطفى", style: TextStyle(color: Color(0xFFFF6D00), fontWeight: FontWeight.bold)),
            actions: [
              IconButton(icon: const Icon(Icons.map_outlined), tooltip: "فتح الخريطة", onPressed: _openGoogleMaps),
              IconButton(
                icon: Icon(AppHelper.isSoundEnabled ? Icons.volume_up : Icons.volume_off),
                onPressed: () {
                  setState(() => AppHelper.isSoundEnabled = !AppHelper.isSoundEnabled);
                  AppHelper.playClick();
                },
              ),
              IconButton(icon: const Icon(Icons.receipt_long), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MyOrdersScreen(uid: widget.uid)))),
            ],
          ),
          body: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                color: const Color(0xFF1A1A1A),
                child: Column(
                  children: [
                    DropdownButtonFormField<String>(
                      value: _zone,
                      dropdownColor: const Color(0xFF2C2C2C),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      decoration: const InputDecoration(labelText: "اختر منطقتك (القاهرة الكبرى والمدن الجديدة)", labelStyle: TextStyle(color: Colors.orange), enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.orange))),
                      items: allCairoZones.map((z) => DropdownMenuItem(value: z, child: Text(z))).toList(),
                      onChanged: (v) => setState(() => _zone = v!),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.orange.withOpacity(0.18), borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        discount ? "خصم 15% مفعل لأول 3 طلبات (متبقي ${3 - count}) • الدفع نقدي" : "الدفع نقدي (أو إنستاباي/محفظة بالاتفاق مع الكابتن)",
                        style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: ["مطاعم", "ماركت", "صيدليات", "وصلني مشوار", "اطلب أي حاجة"].map((c) {
                    bool sel = _cat == c;
                    return Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                        label: Text(c, style: TextStyle(color: sel ? Colors.white : Colors.black, fontWeight: FontWeight.bold)),
                        selected: sel,
                        selectedColor: const Color(0xFFE65100),
                        onPressed: (_) {
                          AppHelper.playClick();
                          setState(() => _cat = c);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              Expanded(child: _buildBody(u, discount)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(Map<String, dynamic> u, bool discount) {
    if (_cat == "وصلني مشوار") {
      return RideBookingWidget(uid: widget.uid, user: u, zone: _zone, hasDiscount: discount);
    }
    if (_cat == "اطلب أي حاجة") {
      return CustomOrderWidget(uid: widget.uid, user: u, zone: _zone, hasDiscount: discount);
    }
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('stores').where('zoneName', isEqualTo: _zone).where('category', isEqualTo: _cat).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        if (snap.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text("لا توجد متاجر مسجلة في هذا القسم بمنطقتك حالياً"),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => setState(() => _cat = "اطلب أي حاجة"),
                  child: const Text("اطلب من أي مكان عبر (اطلب أي حاجة)"),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: snap.data!.docs.length,
          itemBuilder: (context, i) {
            var s = snap.data!.docs[i];
            return Card(
              child: ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFFE65100), child: Icon(Icons.store, color: Colors.white)),
                title: Text(s['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text("${s['category']} - ${s['zoneName']}"),
                trailing: ElevatedButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderConfirmScreen(uid: widget.uid, user: u, zone: _zone, type: _cat, storeName: s['name'] ?? '', storeLat: (s['lat'] ?? 30.0131).toDouble(), storeLng: (s['lng'] ?? 31.3189).toDouble(), hasDiscount: discount))),
                  child: const Text("اطلب"),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

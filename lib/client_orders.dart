import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'main.dart';

class MyOrdersScreen extends StatelessWidget {
  final String uid;
  const MyOrdersScreen({super.key, required this.uid});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("طلباتي")),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('orders').where('clientId', isEqualTo: uid).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return ListView.builder(
            itemCount: snap.data!.docs.length,
            itemBuilder: (context, i) {
              var data = snap.data!.docs[i].data() as Map<String, dynamic>;
              String st = data['status'] == 'pending' ? 'بانتظار كابتن' : (data['status'] == 'accepted' ? 'مع الكابتن ${data['driverName']}' : 'مكتمل');
              return Card(
                child: ListTile(
                  title: Text("${data['storeName']} - ${data['clientPrice']} ج.م"),
                  subtitle: Text("${data['details']}\nالحالة: $st"),
                  trailing: data['status'] == 'accepted' ? IconButton(icon: const Icon(Icons.call, color: Colors.green), onPressed: () => AppHelper.callPhone(data['driverPhone'] ?? '')) : null,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

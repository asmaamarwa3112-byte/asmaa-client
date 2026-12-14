import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../utils/client_helpers.dart';

class ClientChatScreen extends StatefulWidget {
  final String orderId;
  final String title;

  const ClientChatScreen({
    super.key,
    required this.orderId,
    this.title = 'المحادثة المباشرة',
  });

  @override
  State<ClientChatScreen> createState() => _ClientChatScreenState();
}

class _ClientChatScreenState extends State<ClientChatScreen> {
  final _msgCtrl = TextEditingController();
  bool _isUploading = false;
  static const Color kPrimary = Color(0xFF880E4F);

  CollectionReference get _messagesRef => FirebaseFirestore.instance
      .collection('orders')
      .doc(widget.orderId)
      .collection('messages');

  Future<void> _sendText({String? imageUrl}) async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty && imageUrl == null) return;
    _msgCtrl.clear();
    await ClientHelpers.playClick();

    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    await _messagesRef.add({
      'senderId': uid,
      'senderRole': 'client',
      'text': text,
      'imageUrl': imageUrl,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _sendImage(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source, imageQuality: 70);
    if (picked == null) return;

    setState(() => _isUploading = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final ref = FirebaseStorage.instance
          .ref('chat_images/${widget.orderId}/${uid}_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await ref.putFile(File(picked.path));
      final url = await ref.getDownloadURL();
      await _sendText(imageUrl: url);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر رفع الصورة، حاول مرة أخرى')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _sendCurrentLocation() async {
    final pos = await ClientHelpers.getCurrentPositionSafe();
    if (pos == null) return;
    final link = 'https://google.com{pos.latitude},${pos.longitude}';
    _msgCtrl.text = 'موقعي الحالي على الخريطة:\n$link';
    await _sendText();
  }
  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFFDF8FA),
        appBar: AppBar(
          backgroundColor: kPrimary,
          foregroundColor: Colors.white,
          title: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              icon: const Icon(Icons.my_location),
              tooltip: 'إرسال موقعي الحالي',
              onPressed: _sendCurrentLocation,
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: _messagesRef.orderBy('createdAt', descending: true).snapshots(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator(color: kPrimary));
                  }
                  final docs = snap.data!.docs;
                  if (docs.isEmpty) {
                    return const Center(
                      child: Text('ابدأ المحادثة الآن...', style: TextStyle(color: Colors.black54)),
                    );
                  }
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: docs.length,
                    itemBuilder: (_, i) {
                      final m = docs[i].data() as Map<String, dynamic>;
                      final isMe = m['senderId'] == uid;
                      final String? imgUrl = m['imageUrl'];
                      final String txt = (m['text'] ?? '').toString();

                      return Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(10),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.75,
                          ),
                          decoration: BoxDecoration(
                            color: isMe ? kPrimary : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3)],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (imgUrl != null && imgUrl.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(imgUrl, fit: BoxFit.cover),
                                  ),
                                ),
                              if (txt.isNotEmpty)
                                Text(
                                  txt,
                                  style: TextStyle(
                                    color: isMe ? Colors.white : Colors.black87,
                                    fontSize: 14,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            if (_isUploading)
              const LinearProgressIndicator(color: kPrimary),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              color: Colors.white,
              child: SafeArea(
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.camera_alt, color: kPrimary),
                      onPressed: _isUploading ? null : () => _sendImage(ImageSource.camera),
                    ),
                    IconButton(
                      icon: const Icon(Icons.photo, color: kPrimary),
                      onPressed: _isUploading ? null : () => _sendImage(ImageSource.gallery),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _msgCtrl,
                        decoration: InputDecoration(
                          hintText: 'اكتب رسالتك هنا...',
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          filled: true,
                          fillColor: Colors.grey.shade100,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    CircleAvatar(
                      backgroundColor: kPrimary,
                      child: IconButton(
                        icon: const Icon(Icons.send, color: Colors.white, size: 18),
                        onPressed: () => _sendText(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

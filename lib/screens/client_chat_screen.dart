import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/client_helpers.dart';

class ClientChatScreen extends StatefulWidget {
  final String chatDocPath;
  final String title;

  const ClientChatScreen({
    super.key,
    required this.chatDocPath,
    this.title = 'المحادثة المباشرة',
  });

  @override
  State<ClientChatScreen> createState() => _ClientChatScreenState();
}

class _ClientChatScreenState extends State<ClientChatScreen> {
  final _msgCtrl = TextEditingController();
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  String _myId = 'client';
  String _myPhone = '';
  String _myName = 'عميل';
  bool _isRecording = false;
  bool _isSending = false;
  String? _playingMsgId;

  static const Color kPrimary = Color(0xFF880E4F);

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _myPhone = prefs.getString('client_phone') ?? prefs.getString('client_id') ?? '';
      _myId = _myPhone.isNotEmpty ? _myPhone : (prefs.getString('client_id') ?? 'client');
      _myName = prefs.getString('client_name') ?? 'عميل';
    });
  }

  CollectionReference get _messagesRef =>
      FirebaseFirestore.instance.collection(widget.chatDocPath);

  Future<void> _sendMessage({
    String? text,
    String? imageBase64,
    String? audioBase64,
  }) async {
    final cleanText = (text ?? _msgCtrl.text).trim();
    if (cleanText.isEmpty && imageBase64 == null && audioBase64 == null) return;

    if (text == null) _msgCtrl.clear();
    setState(() => _isSending = true);
    await ClientHelpers.playClick();

    final db = FirebaseFirestore.instance;
    final String previewText = cleanText.isNotEmpty
        ? cleanText
        : (imageBase64 != null ? '📷 صورة مرفقة' : '🎤 رسالة صوتية');

    try {
      await _messagesRef.add({
        'senderId': _myId,
        'senderPhone': _myPhone,
        'senderName': _myName,
        'senderRole': 'client',
        'text': cleanText,
        'imageBase64': imageBase64,
        'audioBase64': audioBase64,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (widget.chatDocPath.startsWith('support_chats/')) {
        final parts = widget.chatDocPath.split('/');
        if (parts.length >= 2) {
          final docId = parts[1];
          await db.collection('support_chats').doc(docId).set({
            'userId': _myId,
            'clientId': _myId,
            'phone': _myPhone,
            'name': _myName,
            'senderName': _myName,
            'role': 'client',
            'userType': 'client',
            'lastMessage': previewText,
            'unreadByAdmin': true,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

          await db.collection('admin_live_alerts').add({
            'type': 'client_support_msg',
            'title': 'رسالة دعم من عميل: $_myName',
            'body': '$_myPhone: $previewText',
            'userId': _myId,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      imageQuality: 45,
      maxWidth: 700,
    );
    if (picked == null) return;
    final bytes = await File(picked.path).readAsBytes();
    await _sendMessage(imageBase64: base64Encode(bytes));
  }

  Future<void> _toggleRecordVoice() async {
    if (_isRecording) {
      final path = await _recorder.stop();
      setState(() => _isRecording = false);
      if (path != null) {
        final bytes = await File(path).readAsBytes();
        if (bytes.isNotEmpty) {
          await _sendMessage(audioBase64: base64Encode(bytes));
        }
      }
    } else {
      if (await _recorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        final filePath = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: filePath);
        setState(() => _isRecording = true);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('يرجى السماح بصلاحية الميكروفون للتسجيل الصوتي')),
          );
        }
      }
    }
  }

  Future<void> _playVoice(String msgId, String audioBase64) async {
    try {
      if (_playingMsgId == msgId) {
        await _audioPlayer.stop();
        setState(() => _playingMsgId = null);
        return;
      }
      final bytes = base64Decode(audioBase64);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/play_$msgId.m4a');
      await file.writeAsBytes(bytes);
      setState(() => _playingMsgId = msgId);
      await _audioPlayer.play(DeviceFileSource(file.path));
      _audioPlayer.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _playingMsgId = null);
      });
    } catch (_) {
      if (mounted) setState(() => _playingMsgId = null);
    }
  }

  Future<void> _sendMyLocation() async {
    final pos = await ClientHelpers.getCurrentPositionSafe();
    if (pos == null) return;
    await _sendMessage(
            text: 'موقعي الحالي:\nhttps://google.com{pos.latitude},${pos.longitude}',
    );
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _recorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
              onPressed: _sendMyLocation,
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
                      child: Text('ابدأ المحادثة بالنص أو الصورة أو الصوت...', style: TextStyle(color: Colors.black54)),
                    );
                  }
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: docs.length,
                    itemBuilder: (_, i) {
                      final d = docs[i];
                      final m = d.data() as Map<String, dynamic>;
                      final isMe = m['senderId'] == _myId || m['senderRole'] == 'client';
                      final String txt = (m['text'] ?? '').toString();
                      final String? imgB64 = m['imageBase64'];
                      final String? audB64 = m['audioBase64'];
                      final bool isPlaying = _playingMsgId == d.id;

                      return Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(10),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.76,
                          ),
                          decoration: BoxDecoration(
                            color: isMe ? kPrimary : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3)],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (imgB64 != null && imgB64.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.memory(base64Decode(imgB64), fit: BoxFit.cover),
                                  ),
                                ),
                              if (audB64 != null && audB64.isNotEmpty)
                                InkWell(
                                  onTap: () => _playVoice(d.id, audB64),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isPlaying ? Icons.stop_circle : Icons.play_circle_fill,
                                        color: isMe ? Colors.white : kPrimary,
                                        size: 32,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isPlaying ? 'جاري التشغيل...' : 'رسالة صوتية (اضغط للاستماع)',
                                        style: TextStyle(
                                          color: isMe ? Colors.white : Colors.black87,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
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
            if (_isSending) const LinearProgressIndicator(color: kPrimary),
            if (_isRecording)
              Container(
                width: double.infinity,
                color: Colors.red.shade700,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
                child: const Text(
                  'جاري تسجيل الصوت... اضغط على المايك مرة أخرى للإرسال',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              color: Colors.white,
              child: SafeArea(
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.camera_alt, color: kPrimary),
                      tooltip: 'تصوير بالكاميرا',
                      onPressed: _isSending ? null : () => _pickAndSendImage(ImageSource.camera),
                    ),
                    IconButton(
                      icon: const Icon(Icons.photo, color: kPrimary),
                      tooltip: 'اختيار صورة',
                      onPressed: _isSending ? null : () => _pickAndSendImage(ImageSource.gallery),
                    ),
                    IconButton(
                      icon: Icon(
                        _isRecording ? Icons.stop_circle : Icons.mic,
                        color: _isRecording ? Colors.red : kPrimary,
                        size: 26,
                      ),
                      tooltip: 'تسجيل صوتي',
                      onPressed: _isSending ? null : _toggleRecordVoice,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _msgCtrl,
                        decoration: InputDecoration(
                          hintText: 'اكتب رسالة...',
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
                    const SizedBox(width: 4),
                    CircleAvatar(
                      backgroundColor: kPrimary,
                      child: IconButton(
                        icon: const Icon(Icons.send, color: Colors.white, size: 18),
                        onPressed: _isSending ? null : () => _sendMessage(),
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

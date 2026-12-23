import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';

class RideChatScreen extends StatefulWidget {
  static bool isChatOpen = false;
  final String rideId;
  final String senderRole; // 'client' or 'driver'
  final String senderName;
  final String recipientName;

  const RideChatScreen({
    super.key,
    required this.rideId,
    required this.senderRole,
    required this.senderName,
    required this.recipientName,
  });

  @override
  State<RideChatScreen> createState() => _RideChatScreenState();
}

class _RideChatScreenState extends State<RideChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<String> _predefinedMessages = [
    'Je suis arrivé au point de rendez-vous.',
    'J\'ai un léger retard (environ 5 min).',
    'D\'accord, je vous attends.',
    'Où vous situez-vous exactement ?',
  ];

  late final Stream<QuerySnapshot> _messagesStream;

  @override
  void initState() {
    super.initState();
    RideChatScreen.isChatOpen = true;
    _messagesStream = FirebaseFirestore.instance
        .collection('rides')
        .doc(widget.rideId)
        .collection('messages')
        .orderBy('createdAt')
        .snapshots();
  }

  void _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();

    await FirebaseFirestore.instance
        .collection('rides')
        .doc(widget.rideId)
        .collection('messages')
        .add({
          'text': text,
          'senderRole': widget.senderRole,
          'senderName': widget.senderName,
          'createdAt': FieldValue.serverTimestamp(),
          'status': 'sent',
        });

    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendLocationMessage() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Autorisation de localisation refusée');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      final locationText =
          '📍 Position Partagée : https://maps.google.com/?q=' +
          position.latitude.toString() +
          ',' +
          position.longitude.toString();
      await FirebaseFirestore.instance
          .collection('rides')
          .doc(widget.rideId)
          .collection('messages')
          .add({
            'text': locationText,
            'senderRole': widget.senderRole,
            'senderName': widget.senderName,
            'createdAt': FieldValue.serverTimestamp(),
            'status': 'sent',
          });
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Impossible de partager la position GPS.'),
          ),
        );
    }
  }

  Future<void> _openSharedLocation(String text) async {
    final start = text.indexOf('https://maps.google.com/');
    if (start < 0) return;
    final uri = Uri.tryParse(text.substring(start));
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible d’ouvrir la carte.')),
      );
  }

  void _markMessagesAsRead(List<QueryDocumentSnapshot> docs) {
    final unreadDocs = docs.where((doc) {
      final data = doc.data() as Map<String, dynamic>;
      return data['senderRole'] != widget.senderRole &&
          data['status'] != 'read';
    }).toList();

    if (unreadDocs.isNotEmpty) {
      for (var doc in unreadDocs) {
        doc.reference.update({'status': 'read'});
      }
    }
  }

  @override
  void dispose() {
    RideChatScreen.isChatOpen = false;
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildPredefinedMessages() {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: context.bg,
        border: Border(top: BorderSide(color: context.divider.withAlpha(30))),
      ),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: _predefinedMessages.length,
        itemBuilder: (context, index) {
          final msg = _predefinedMessages[index];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () {
                _messageController.text = msg;
                _sendMessage();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: context.primary.withAlpha(20),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: context.primary.withAlpha(40)),
                ),
                child: Center(
                  child: Text(
                    msg,
                    style: TextStyle(
                      color: context.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: context.surface,
        foregroundColor: context.textPrimary,
        elevation: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: context.primary.withAlpha(30),
              child: Icon(
                widget.senderRole == 'driver'
                    ? Icons.person
                    : Icons.directions_car,
                size: 18,
                color: context.primary,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.recipientName,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimary,
                  ),
                ),
                Text(
                  'En ligne',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.success,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return Center(
                    child: CircularProgressIndicator(color: context.primary),
                  );
                }

                final messages = snapshot.data!.docs;

                if (messages.isNotEmpty) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _markMessagesAsRead(messages);
                  });
                }

                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          size: 48,
                          color: context.divider,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Démarrez la conversation',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index].data() as Map<String, dynamic>;
                    final isMe = msg['senderRole'] == widget.senderRole;
                    final timestamp = (msg['createdAt'] as Timestamp?)
                        ?.toDate();
                    final timeStr = timestamp != null
                        ? '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}'
                        : '';

                    final isRead = msg['status'] == 'read';
                    final String text = msg['text'] ?? '';
                    final bool isGPS = text.contains('Position Partagée');

                    if (isGPS) {
                      return Align(
                        alignment: isMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Card(
                          child: TextButton.icon(
                            onPressed: () => _openSharedLocation(text),
                            icon: const Icon(Icons.location_on),
                            label: const Text(
                              'Position partagée · Ouvrir la carte',
                            ),
                          ),
                        ),
                      );
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: isMe
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.start,
                        children: [
                          Container(
                            constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.72,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isMe ? context.primary : context.surface,
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(16),
                                topRight: const Radius.circular(16),
                                bottomLeft: Radius.circular(isMe ? 16 : 4),
                                bottomRight: Radius.circular(isMe ? 4 : 16),
                              ),
                              border: isMe
                                  ? null
                                  : Border.all(color: context.divider),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withAlpha(10),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: isMe
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              children: [
                                Text(
                                  msg['text'] ?? '',
                                  style: TextStyle(
                                    color: isMe
                                        ? Colors.white
                                        : context.textPrimary,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      timeStr,
                                      style: TextStyle(
                                        color: isMe
                                            ? Colors.white.withAlpha(180)
                                            : context.textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                    if (isMe) ...[
                                      const SizedBox(width: 4),
                                      Icon(
                                        isRead ? Icons.done_all : Icons.done,
                                        size: 14,
                                        color: isRead
                                            ? Colors.cyanAccent
                                            : Colors.white70,
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // Predefined messages horizontal bar
          _buildPredefinedMessages(),

          Container(
            padding: EdgeInsets.only(
              left: 16,
              right: 8,
              top: 10,
              bottom: MediaQuery.of(context).padding.bottom + 10,
            ),
            decoration: BoxDecoration(
              color: context.surface,
              border: Border(top: BorderSide(color: context.divider)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(Icons.my_location, color: context.primary),
                  onPressed: _sendLocationMessage,
                  tooltip: 'Partager ma position',
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: context.bg,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: context.divider),
                    ),
                    child: TextField(
                      controller: _messageController,
                      style: TextStyle(color: context.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Votre message...',
                        hintStyle: TextStyle(color: context.textSecondary),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _sendMessage,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: AppTheme.getPrimaryGradient(context),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.send,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

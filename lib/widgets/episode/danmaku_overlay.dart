import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

class DanmakuItem {
  final String id;
  final String uid;
  final String author;
  final String text;
  final int timestampSec;

  const DanmakuItem({
    required this.id,
    required this.uid,
    required this.author,
    required this.text,
    required this.timestampSec,
  });

  factory DanmakuItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return DanmakuItem(
      id: doc.id,
      uid: (d['uid'] ?? '').toString(),
      author: (d['author'] ?? 'Anon').toString(),
      text: (d['text'] ?? '').toString(),
      timestampSec: (d['timestampSec'] is int)
          ? d['timestampSec'] as int
          : int.tryParse((d['timestampSec'] ?? 0).toString()) ?? 0,
    );
  }
}

/// Manages real-time timestamped Danmaku comments for an episode.
class EpisodeDanmakuController {
  final String episodeId;
  List<DanmakuItem> items = const [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;

  EpisodeDanmakuController(this.episodeId);

  void startListening(VoidCallback onUpdated) {
    _sub?.cancel();
    if (Firebase.apps.isEmpty) return;
    _sub = FirebaseFirestore.instance
        .collection('episodes')
        .doc(episodeId)
        .collection('danmaku')
        .orderBy('timestampSec')
        .limit(120)
        .snapshots()
        .listen((qs) {
      items = qs.docs.map(DanmakuItem.fromDoc).toList();
      onUpdated();
    }, onError: (_) {});
  }

  Future<bool> postDanmaku({
    required String text,
    required int timestampSec,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    final clean = text.trim();
    if (user == null || clean.isEmpty || clean.length > 80) return false;
    try {
      await FirebaseFirestore.instance
          .collection('episodes')
          .doc(episodeId)
          .collection('danmaku')
          .add({
        'uid': user.uid,
        'author': user.displayName?.isNotEmpty == true ? user.displayName : 'Wibu',
        'text': clean,
        'timestampSec': timestampSec.clamp(0, 86400),
        'createdAtMs': DateTime.now().millisecondsSinceEpoch,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _sub?.cancel();
  }
}

/// Renders active Danmaku comments matching current playback position window.
class DanmakuOverlayLayer extends StatelessWidget {
  final List<DanmakuItem> items;
  final Duration currentPosition;

  const DanmakuOverlayLayer({
    super.key,
    required this.items,
    required this.currentPosition,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final sec = currentPosition.inSeconds;
    final visible = items
        .where((e) => sec >= e.timestampSec && sec <= e.timestampSec + 5)
        .take(5)
        .toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, left: 10, right: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (int i = 0; i < visible.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.52),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  visible[i].text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: i.isEven ? Colors.white : const Color(0xFFFFD166),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    shadows: const [
                      Shadow(color: Colors.black, blurRadius: 4),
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

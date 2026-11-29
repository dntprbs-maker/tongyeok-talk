import 'guest_summary.dart';
import 'past_chats_screen.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'guest_chat_screen.dart';
import 'app_language.dart';
import 'chat_kind.dart';
import 'conversation_row_card.dart';
import 'local_archive.dart';

Future<void> syncGuestArchive(String id) async {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  final room = await guestApi('read', {'id': id});
  if (FirebaseAuth.instance.currentUser?.uid != uid) return;
  final rows =
      (room['messages'] as List)
          .map(
            (m) => <String, dynamic>{
              ...Map<String, dynamic>.from(m as Map),
              'mine': m['sender'] == 'member',
            },
          )
          .toList();
  if (rows.isEmpty) return;
  final name =
      (room['guestName'] as String? ?? '').isNotEmpty
          ? room['guestName'] as String
          : AppLanguage.instance.text('guestBadge');
  await LocalArchive.instance.save(uid, 'guest:$id', name, true, rows);
  if (room['status'] == 'ended' &&
      rows.every((m) => ['done', 'failed'].contains(m['status']))) {
    await guestApi('ack', {'id': id, 'ids': rows.map((m) => m['id']).toList()});
  }
}

class SavedRoomRow {
  final String id;
  final Map<String, dynamic>? saved, live;
  const SavedRoomRow(this.id, this.saved, this.live);
  bool get guest => live != null || saved?['guest'] == true;
  int get time {
    final persisted = (saved?['time'] as num?)?.toInt() ?? 0;
    final server =
        (live?['lastSendAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
    return persisted > server ? persisted : server;
  }

  Widget tile(BuildContext context) {
    final name =
        guest
            ? guestListName(context, saved, live?['guestName'] as String?)
            : saved?['name'] as String? ?? tr(context, 'unknownUser');
    return ChatRowCard(
      onTap:
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder:
                  (_) =>
                      live != null
                          ? GuestMemberChat(id: id.substring('guest:'.length))
                          : SavedChatScreen(
                            room: id,
                            name: name,
                            guest: guest,
                            closed: guest,
                          ),
            ),
          ),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const ChatBubbleAvatar(),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: guest ? GuestRoomDetails(saved: saved, lastSend: time) : null,
      ),
    );
  }
}

List<String> orderConversationIds(
  Map<String, int> live,
  Map<String, SavedRoomRow> saved,
) {
  final ids = {...live.keys, ...saved.keys}.toList();
  int time(String id) => live[id] ?? saved[id]!.time;
  return ids..sort((a, b) {
    final byTime = time(b).compareTo(time(a));
    return byTime == 0 ? a.compareTo(b) : byTime;
  });
}

class GuestRoomsList extends StatefulWidget {
  final Widget Function(Map<String, SavedRoomRow>) builder;
  const GuestRoomsList({super.key, required this.builder});
  @override
  State<GuestRoomsList> createState() => _GuestRoomsListState();
}

class _GuestRoomsListState extends State<GuestRoomsList> {
  late final _rooms =
      FirebaseFirestore.instance
          .collection('guestRooms')
          .where('owner', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
          .snapshots();
  late final _history = LocalArchive.instance.rooms(
    FirebaseAuth.instance.currentUser!.uid,
  );

  final _syncing = <String>{};
  final _savedRevision = <String, String>{};
  final _latestRevision = <String, String>{};
  String? _error;
  void _sync(String id, String revision) {
    _latestRevision[id] = revision;
    if (_syncing.contains(id) || _savedRevision[id] == revision) return;
    _syncing.add(id);
    syncGuestArchive(id)
        .then((_) {
          _savedRevision[id] = revision;
          if (mounted && _error != null) setState(() => _error = null);
        })
        .catchError((Object _) {
          if (mounted && _error == null) {
            setState(() => _error = 'archiveError');
          }
        })
        .whenComplete(() {
          _syncing.remove(id);
          final next = _latestRevision[id];
          if (mounted && next != null && next != revision) {
            _sync(id, next);
          }
        });
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _rooms,
        builder: (context, snapshot) {
          final docs = snapshot.data?.docs ?? [];
          for (final doc in docs) {
            final d = doc.data();
            if (d['archivedAt'] == null && (d['count'] as int? ?? 0) > 0) {
              _sync(doc.id, '${d['updatedAt']}');
            }
          }
          final now = DateTime.now();
          final rooms =
              docs
                  .where(
                    (d) =>
                        joinedGuestRoomExpiry(d.data())?.isAfter(now) == true,
                  )
                  .toList()
                ..sort(
                  (a, b) => (b.data()['updatedAt'] as Timestamp).compareTo(
                    a.data()['updatedAt'] as Timestamp,
                  ),
                );
          return StreamBuilder<List<Map<String, dynamic>>>(
            stream: _history,
            builder: (context, archive) {
              final saved = {
                for (final row in archive.data ?? <Map<String, dynamic>>[])
                  row['room'] as String: row,
              };
              final active = {
                for (final doc in rooms) 'guest:${doc.id}': doc.data(),
              };
              final records = {
                for (final key in {...active.keys, ...saved.keys})
                  key: SavedRoomRow(key, saved[key], active[key]),
              };
              final list = widget.builder(records);
              if (snapshot.hasError || archive.hasError || _error != null) {
                return SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Text(tr(context, _error ?? 'archiveError')),
                    ),
                    list,
                  ],
                );
              }
              return list;
            },
          );
        },
      );
}

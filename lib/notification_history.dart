import 'dart:convert';

import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chapters.dart';
import 'cache.dart';
import 'komiku.dart';
import 'komiku_cover.dart';

const _prefix = 'chapter_notification_history_';
final notificationHistoryChanges = ValueNotifier<int>(0);

String notificationHistoryId(String comicId, String chapterId) =>
    sha256.convert(utf8.encode('$comicId\u0000$chapterId')).toString();

class ChapterNotification {
  ChapterNotification({required this.id, required this.comic, required this.chapterLabel,
    required this.createdAt, this.read = false});
  final String id, chapterLabel;
  final FavoriteComic comic;
  final DateTime createdAt;
  final bool read;

  Map<String, dynamic> toJson() => {'id': id, 'comic': comic.toJson(), 'chapter': chapterLabel,
    'createdAt': createdAt.toIso8601String(), 'read': read};
  factory ChapterNotification.fromJson(Map<String, dynamic> value) => ChapterNotification(
    id: value['id'] as String, comic: FavoriteComic.fromJson(value['comic'] as Map<String, dynamic>),
    chapterLabel: value['chapter'] as String, createdAt: DateTime.parse(value['createdAt'] as String),
    read: value['read'] == true);
  ChapterNotification markRead() => ChapterNotification(id: id, comic: comic,
    chapterLabel: chapterLabel, createdAt: createdAt, read: true);
}

class NotificationHistory {
  static Future<List<ChapterNotification>> all() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final result = <ChapterNotification>[];
    for (final key in prefs.getKeys().where((key) => key.startsWith(_prefix))) {
      try {
        result.add(ChapterNotification.fromJson(jsonDecode(prefs.getString(key)!) as Map<String, dynamic>));
      } catch (_) { /* Ignore malformed entries without losing the others. */ }
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  static Future<void> add(ChapterNotification entry) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final key = '$_prefix${entry.id}';
    if (!prefs.containsKey(key)) await prefs.setString(key, jsonEncode(entry.toJson()));
    notificationHistoryChanges.value++;
  }

  static Future<void> markRead(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final key = '$_prefix$id';
    final raw = prefs.getString(key);
    if (raw == null) return;
    final entry = ChapterNotification.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    await prefs.setString(key, jsonEncode(entry.markRead().toJson()));
    notificationHistoryChanges.value++;
  }

  static Future<void> markAllRead() async {
    for (final entry in await all()) {
      if (!entry.read) await markRead(entry.id);
    }
  }

  static Future<void> remove(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_prefix$id');
    notificationHistoryChanges.value++;
  }
}

class NotificationHistoryPage extends StatefulWidget {
  const NotificationHistoryPage({super.key});
  @override State<NotificationHistoryPage> createState() => _NotificationHistoryPageState();
}

class _NotificationHistoryPageState extends State<NotificationHistoryPage> {
  late Future<List<ChapterNotification>> entries;
  @override void initState() { super.initState(); refresh(); }
  void refresh() { entries = NotificationHistory.all(); }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifikasi'), actions: [
      TextButton(onPressed: () async { await NotificationHistory.markAllRead(); if (mounted) setState(refresh); },
        child: const Text('Tandai dibaca')),
    ]),
    body: FutureBuilder<List<ChapterNotification>>(future: entries, builder: (context, snapshot) {
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final items = snapshot.data!;
      if (items.isEmpty) return const Center(child: Text('Belum ada notifikasi chapter baru.'));
      return ListView.builder(itemCount: items.length, itemBuilder: (context, index) {
        final entry = items[index];
        return Dismissible(key: ValueKey(entry.id), direction: DismissDirection.horizontal,
          background: Container(color: Theme.of(context).colorScheme.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 24), alignment: Alignment.centerLeft,
            child: const Icon(Icons.delete_outline)),
          secondaryBackground: Container(color: Theme.of(context).colorScheme.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 24), alignment: Alignment.centerRight,
            child: const Icon(Icons.delete_outline)),
          onDismissed: (_) { setState(() => items.removeAt(index)); NotificationHistory.remove(entry.id); },
          child: ListTile(
            leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 48, height: 64,
              child: entry.comic.id.startsWith(komikuPrefix)
                ? KomikuCover(id: entry.comic.id, url: entry.comic.cover)
                : entry.comic.cover.startsWith('https://')
                ? CachedComicImage(url: entry.comic.cover, errorWidget: const ColoredBox(color: Color(0xff513a30), child: Icon(Icons.menu_book, color: Colors.white70)))
                : const ColoredBox(color: Color(0xff513a30), child: Icon(Icons.menu_book, color: Colors.white70)))),
            trailing: entry.read ? null : Icon(Icons.circle, size: 10, color: Theme.of(context).colorScheme.primary, semanticLabel: 'Belum dibaca'),
            title: Text('Chapter baru tersedia!', style: TextStyle(fontWeight: entry.read ? FontWeight.normal : FontWeight.bold)),
            subtitle: Text('${entry.comic.title} · ${entry.chapterLabel}'),
            onTap: () async {
              await NotificationHistory.markRead(entry.id);
              if (!context.mounted) return;
              setState(refresh);
              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ChapterListPage(
                id: entry.comic.id, title: entry.comic.title, cover: entry.comic.cover, description: entry.comic.description)));
            },
          ));
      });
    }),
  );
}

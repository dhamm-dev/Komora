import 'dart:convert';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'chapters.dart';

class ChapterNotification {
  const ChapterNotification({required this.id, required this.title, required this.chapter, required this.time});
  final String id, title, chapter;
  final int time;
  static List<ChapterNotification> parse(String body) {
    try {
      final value = jsonDecode(body);
      if (value is! List) return [];
      return value.whereType<Map<String, dynamic>>().where((e) => e['id'] is String && e['title'] is String && e['chapter'] is String && e['time'] is int)
          .map((e) => ChapterNotification(id: e['id'] as String, title: e['title'] as String, chapter: e['chapter'] as String, time: e['time'] as int)).toList();
    } catch (_) { return []; }
  }
}

class ChapterNotificationsPage extends StatefulWidget {
  const ChapterNotificationsPage({super.key});
  @override State<ChapterNotificationsPage> createState() => _ChapterNotificationsPageState();
}
class _ChapterNotificationsPageState extends State<ChapterNotificationsPage> with WidgetsBindingObserver {
  static const channel = MethodChannel('dev.dhamm.komora/updates');
  late Future<List<ChapterNotification>> events;
  bool enabled = true;
  @override void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); refresh(); }
  @override void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) refresh(); }
  void refresh() {
    events = channel.invokeMethod<String>('notificationEvents').then((v) => ChapterNotification.parse(v ?? '[]'));
    channel.invokeMethod<bool>('notificationsEnabled').then((value) { if (mounted) setState(() => enabled = value ?? false); }).catchError((_) {});
    if (mounted) setState(() {});
  }
  Future<void> open(ChapterNotification event) async {
    final items = await FavoriteStore.all();
    final item = items.where((e) => e.id == event.id).firstOrNull;
    if (!mounted) return;
    if (item == null) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Komik ini sudah tidak ada di Favorit.'))); return; }
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ChapterListPage(id: item.id, title: item.title, cover: item.cover, description: item.description)));
  }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Notifikasi'), actions: [
    IconButton(tooltip: 'Hapus riwayat notifikasi', onPressed: () async { await channel.invokeMethod<void>('clearNotificationEvents'); refresh(); }, icon: const Icon(Icons.delete_outline)),
  ]), body: FutureBuilder<List<ChapterNotification>>(future: events, builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: TextButton(onPressed: refresh, child: const Text('Gagal memuat. Coba lagi')));
    final list = snapshot.data ?? [];
    return ListView(padding: const EdgeInsets.all(20), children: [
      if (!enabled) Card(child: ListTile(title: const Text('Notifikasi belum aktif'), subtitle: const Text('Aktifkan izin agar chapter baru dapat muncul di HP.'),
        trailing: TextButton(onPressed: () => channel.invokeMethod<void>('notificationSettings'), child: const Text('Pengaturan')))),
      const Text('Komora memeriksa chapter baru dari komik Favorit sekitar setiap satu jam.'),
      const SizedBox(height: 16),
      if (list.isEmpty) const Text('Belum ada notifikasi chapter baru.'),
      for (final event in list) Card(child: ListTile(title: Text(event.title), subtitle: Text('${event.chapter} sudah tersedia'),
        trailing: const Icon(Icons.chevron_right), onTap: () => open(event))),
    ]);
  }));
}

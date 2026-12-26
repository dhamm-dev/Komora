import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';
import 'cache.dart';
import 'chapters.dart';
import 'chapter_notifications.dart';

const offlineWorkerTask = 'offline_download_worker';
const _offlineWorkerName = 'offline_download_queue';
const _offlineNotification = 7201;

class OfflineChapter {
  const OfflineChapter({required this.comicId, required this.comicTitle, required this.cover, required this.description,
    required this.chapterId, required this.chapterLabel, required this.number, this.paths = const []});
  final String comicId, comicTitle, cover, description, chapterId, chapterLabel;
  final num number;
  final List<String> paths;
  Map<String, dynamic> toJson() => {'comicId': comicId, 'comicTitle': comicTitle, 'cover': cover, 'description': description,
    'chapterId': chapterId, 'chapterLabel': chapterLabel, 'number': number, 'paths': paths};
  factory OfflineChapter.fromJson(Map<String, dynamic> j) => OfflineChapter(comicId: j['comicId'] as String, comicTitle: j['comicTitle'] as String,
    cover: j['cover'] as String? ?? '', description: j['description'] as String? ?? '', chapterId: j['chapterId'] as String,
    chapterLabel: j['chapterLabel'] as String, number: j['number'] as num, paths: (j['paths'] as List).cast<String>());
}

class NoStorageSpace implements Exception {}

class OfflineManager extends ChangeNotifier {
  OfflineManager._() : _testRoot = null, _pagesOverride = null, _imageOverride = null, _freeOverride = null,
    _downloadCache = KomoraCache.downloadCache;
  @visibleForTesting
  OfflineManager.forTesting({required Directory root, required Future<List<Uri>> Function(String) pages,
      Future<File> Function(Uri)? image, required Future<int?> Function() freeBytes, KomoraCache? downloadCache})
      : _testRoot = root, _pagesOverride = pages, _imageOverride = image, _freeOverride = freeBytes,
        _downloadCache = downloadCache ?? KomoraCache.downloadCache;
  static final instance = OfflineManager._();
  static const _key = 'offline_chapters_v1';
  static const _queueKey = 'offline_pending_v1';
  static const _statusKey = 'offline_worker_status_v1';
  static const _channel = MethodChannel('dev.dhamm.komora/updates');
  final Directory? _testRoot;
  final Future<List<Uri>> Function(String)? _pagesOverride;
  final Future<File> Function(Uri)? _imageOverride;
  final Future<int?> Function()? _freeOverride;
  final KomoraCache _downloadCache;
  bool running = false, _cancelled = false;
  int done = 0, total = 0;
  String status = '';
  List<OfflineChapter> remaining = [];
  Timer? _poll;
  bool _inWorker = false;

  Future<Directory> _inbox() async => Directory('${(await _root()).path}/.queue-inbox').create(recursive: true);

  Future<List<File>> _inboxFiles() async {
    final files = await (await _inbox()).list().where((entry) => entry is File && entry.path.endsWith('.json')).cast<File>().toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  Future<List<OfflineChapter>> _readInbox() async {
    final chapters = <OfflineChapter>[];
    for (final file in await _inboxFiles()) {
      try {
        chapters.addAll((jsonDecode(await file.readAsString()) as List).whereType<Map<String, dynamic>>().map(OfflineChapter.fromJson));
      } on FileSystemException { /* A worker may have consumed this batch. */ }
    }
    return chapters;
  }

  List<OfflineChapter> _unique(Iterable<OfflineChapter> items) {
    final seen = <String>{};
    return items.where((item) => seen.add(item.chapterId)).toList();
  }

  Future<void> _consumeInbox() async {
    for (final file in await _inboxFiles()) {
      final batch = (jsonDecode(await file.readAsString()) as List).whereType<Map<String, dynamic>>().map(OfflineChapter.fromJson);
      remaining = _unique([...remaining, ...batch]);
      // Save before deleting: a worker interrupted here can safely replay the batch.
      await _saveQueue();
      await file.delete();
    }
  }

  Future<void> _writeStatus() async {
    if (!_inWorker) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_statusKey, jsonEncode({'running': running, 'done': done, 'total': total, 'status': status}));
  }

  Future<void> _progressNotification({int? page, int? pages}) async {
    if (!_inWorker || !Platform.isAndroid) return;
    final text = remaining.isEmpty ? status : '${remaining.first.comicTitle} · $status';
    final percent = total == 0 ? 0 : (((done + (page != null && pages != null && pages > 0 ? page / pages : 0)) / total) * 100).floor().clamp(0, 100);
    final notifications = FlutterLocalNotificationsPlugin();
    try { await notifications.show(_offlineNotification, 'Mengunduh chapter', text,
      NotificationDetails(android: AndroidNotificationDetails('komora_chapter_downloads', 'Unduhan chapter',
        channelDescription: 'Progres unduhan chapter', importance: Importance.low, priority: Priority.low,
        ongoing: true, onlyAlertOnce: true, showProgress: true, maxProgress: 100, progress: percent,
        icon: 'ic_notification', actions: const [AndroidNotificationAction('cancel_offline', 'Hentikan', showsUserInterface: true, cancelNotification: false)])),
      payload: 'offline_download'); } catch (_) { /* Downloads remain available without notification permission. */ }
  }

  Future<void> refreshBackgroundStatus() async {
    if (_inWorker || !Platform.isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try {
      final data = jsonDecode(prefs.getString(_statusKey) ?? '{}') as Map<String, dynamic>;
      running = data['running'] == true;
      done = data['done'] as int? ?? 0;
      total = data['total'] as int? ?? 0;
      status = data['status'] as String? ?? '';
      remaining = _unique([...(jsonDecode(prefs.getString(_queueKey) ?? '[]') as List).whereType<Map<String, dynamic>>().map(OfflineChapter.fromJson), ...await _readInbox()]);
      final scheduled = await Workmanager().isScheduledByUniqueName(_offlineWorkerName);
      if (running && !scheduled) {
        running = false;
        status = 'Unduhan terhenti. Coba lagi untuk melanjutkan.';
        await prefs.setString(_statusKey, jsonEncode({'running': false, 'done': done, 'total': total, 'status': status}));
      }
      if (!running && scheduled) running = true;
      total = done + remaining.length;
      notifyListeners();
      if (!running) { _poll?.cancel(); _poll = null; }
    } catch (_) { /* Keep the last visible status. */ }
  }

  Future<void> _enqueue(List<OfflineChapter> selection) async {
    try {
      await requestDownloadNotificationPermission();
      final inbox = await _inbox();
      final name = '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(selection)}';
      final temporary = File('${inbox.path}/$name.tmp');
      await temporary.writeAsString(jsonEncode(selection.map((e) => e.toJson()).toList()), flush: true);
      await temporary.rename('${inbox.path}/$name.json');
      remaining = _unique([...remaining, ...selection]);
      total = done + remaining.length; running = true;
      status = 'Menunggu unduhan...'; notifyListeners();
      await Workmanager().initialize(chapterNotificationDispatcher);
      await Workmanager().registerOneOffTask(_offlineWorkerName, offlineWorkerTask,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.update,
        foregroundServiceConfig: ForegroundServiceConfig(notificationTitle: 'Mengunduh chapter',
          notificationText: 'Menyiapkan unduhan...', notificationChannelId: 'komora_chapter_downloads',
          notificationChannelName: 'Unduhan chapter', notificationId: _offlineNotification,
          foregroundServiceType: ForegroundServiceType.dataSync));
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(refreshBackgroundStatus()));
    } catch (_) {
      running = false; status = 'Gagal menjadwalkan unduhan. Coba lagi.'; notifyListeners();
    }
  }

  Future<bool> runBackgroundQueue() async {
    _inWorker = true;
    await restoreQueue();
    await _consumeInbox();
    if (remaining.isEmpty) return true;
    await start(List.of(remaining));
    final success = remaining.isEmpty || _cancelled;
    final notifications = FlutterLocalNotificationsPlugin();
    try { await notifications.show(7202, success ? 'Unduhan chapter selesai' : 'Unduhan chapter terhenti', status,
      const NotificationDetails(android: AndroidNotificationDetails('komora_download_results', 'Hasil unduhan',
        importance: Importance.defaultImportance, icon: 'ic_notification'))); } catch (_) { /* Notification permission is optional. */ }
    return success;
  }

  Future<void> _saveQueue() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_queueKey, jsonEncode(remaining.map((e) => e.toJson()).toList()))) {
      throw const FileSystemException('Gagal menyimpan antrean unduhan');
    }
  }

  /// Restores unfinished work without automatically starting a network transfer.
  Future<void> restoreQueue() async {
    if (running) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try {
      final saved = jsonDecode(prefs.getString(_queueKey) ?? '[]') as List;
      remaining = _unique([...saved.whereType<Map<String, dynamic>>().map(OfflineChapter.fromJson), if (!_inWorker) ...await _readInbox()]);
      total = remaining.length;
      done = 0;
      if (remaining.isNotEmpty) status = 'Unduhan tertunda. Tekan Coba lagi untuk melanjutkan.';
      notifyListeners();
      if (Platform.isAndroid && !_inWorker && _testRoot == null && await Workmanager().isScheduledByUniqueName(_offlineWorkerName)) {
        await refreshBackgroundStatus();
        _poll?.cancel();
        _poll = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(refreshBackgroundStatus()));
      }
    } catch (_) {
      status = 'Antrean unduhan tidak dapat dibaca.';
      notifyListeners();
    }
  }

  Future<Directory> _root() async => _testRoot != null ? _testRoot.create(recursive: true) : Directory('${(await getApplicationDocumentsDirectory()).path}/komora-downloads').create(recursive: true);
  Future<List<OfflineChapter>> all() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try { return (jsonDecode(prefs.getString(_key) ?? '[]') as List).whereType<Map<String, dynamic>>().map(OfflineChapter.fromJson).toList(); }
    catch (_) { return []; }
  }
  Future<List<Uri>?> pages(String chapterId) async {
    final matches = (await all()).where((e) => e.chapterId == chapterId);
    if (matches.isEmpty) return null;
    final item = matches.first;
    if (item.paths.isEmpty) return null;
    for (final path in item.paths) { if (!await File(path).exists()) return null; }
    return item.paths.map((p) => File(p).uri).toList();
  }
  Future<int> size() async {
    var bytes = 0; final root = await _root();
    await for (final item in root.list(recursive: true, followLinks: false)) { if (item is File) bytes += await item.length(); }
    return bytes;
  }
  Future<void> remove(OfflineChapter chapter) async {
    final items = await all(); items.removeWhere((e) => e.chapterId == chapter.chapterId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(items.map((e) => e.toJson()).toList()));
    final root = await _root();
    final hash = sha256.convert(utf8.encode(chapter.chapterId)).toString();
    final dir = Directory('${root.path}/$hash');
    if (await dir.exists()) await dir.delete(recursive: true);
    notifyListeners();
  }
  void cancel() {
    _cancelled = true; status = 'Menghentikan unduhan...'; notifyListeners();
    if (Platform.isAndroid && !_inWorker && _testRoot == null) {
      unawaited(() async {
        await Workmanager().cancelByUniqueName(_offlineWorkerName);
        running = false; status = 'Unduhan dihentikan. Chapter yang selesai tetap tersimpan.';
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_statusKey, jsonEncode({'running': false, 'done': done, 'total': total, 'status': status}));
        _poll?.cancel(); _poll = null; notifyListeners();
      }());
    }
  }
  Future<void> retry() => start(List.of(remaining));
  Future<void> start(List<OfflineChapter> selection) async {
    if (selection.isEmpty) return;
    if (Platform.isAndroid && !_inWorker && _testRoot == null) { await _enqueue(selection); return; }
    if (running) {
      remaining = _unique([...remaining, ...selection]);
      total = done + remaining.length;
      await _saveQueue();
      notifyListeners();
      return;
    }
    remaining = List.of(selection); total = remaining.length; done = 0; _cancelled = false; running = true; status = 'Menyiapkan unduhan...'; notifyListeners();
    try {
      await _saveQueue();
      await _writeStatus();
      await _progressNotification();
      while (remaining.isNotEmpty && !_cancelled) {
        final item = remaining.first;
        if (await pages(item.chapterId) == null) await _download(item);
        remaining.removeAt(0); done++; await _saveQueue(); await _writeStatus(); await _progressNotification(); notifyListeners();
      }
      status = _cancelled ? 'Unduhan dihentikan. Chapter yang selesai tetap tersimpan.' : 'Unduhan selesai.';
    } on _Cancelled { status = 'Unduhan dihentikan. Chapter yang selesai tetap tersimpan.'; }
    on NoStorageSpace { status = 'Ruang penyimpanan tidak cukup. Kosongkan ruang lalu coba lagi.'; }
    on FileSystemException catch (e) {
      status = e.osError?.errorCode == 28 ? 'Ruang penyimpanan tidak cukup. Kosongkan ruang lalu coba lagi.' : 'Gagal menyimpan chapter. Coba lagi.';
    } catch (_) { status = 'Unduhan gagal. Periksa koneksi lalu coba lagi.'; }
    finally { running = false; await _writeStatus(); notifyListeners(); }
  }
  Future<void> _download(OfflineChapter item) async {
    final urls = await (_pagesOverride?.call(item.chapterId) ?? ChapterApi().pages(item.chapterId));
    if (urls.isEmpty) throw const FormatException('Chapter kosong');
    final root = await _root(); final hash = sha256.convert(utf8.encode(item.chapterId)).toString();
    final temp = Directory('${root.path}/$hash.partial'); final destination = Directory('${root.path}/$hash');
    if (await temp.exists()) await temp.delete(recursive: true);
    await temp.create();
    var moved = false;
    try {
      for (var i = 0; i < urls.length; i++) {
        if (_cancelled) throw const _Cancelled();
        status = '${item.chapterLabel} · halaman ${i + 1}/${urls.length}'; notifyListeners();
        await _writeStatus();
        await _progressNotification(page: i, pages: urls.length);
        final uri = urls[i];
        final cached = await (_imageOverride?.call(uri) ?? _downloadCache.get(uri, headers: comicImageHeaders(uri)));
        try {
          final length = await cached.length();
          int? available;
          try { available = _freeOverride != null ? await _freeOverride() : await _channel.invokeMethod<int>('freeBytes'); } catch (_) { /* File writes still report storage errors. */ }
          if (available != null && available < length + 1024 * 1024) throw NoStorageSpace();
          await cached.copy('${temp.path}/$i.page');
        } finally {
          if (_imageOverride == null) {
            try { await _downloadCache.removeImageIfIdle(uri, evictMemory: false); }
            catch (_) { /* Temporary cache cleanup must not fail a completed copy. */ }
          }
        }
      }
      if (_cancelled) throw const _Cancelled();
      if (await destination.exists()) await destination.delete(recursive: true);
      await temp.rename(destination.path);
      moved = true;
      final saved = OfflineChapter(comicId: item.comicId, comicTitle: item.comicTitle, cover: item.cover, description: item.description,
        chapterId: item.chapterId, chapterLabel: item.chapterLabel, number: item.number,
        paths: [for (var i = 0; i < urls.length; i++) '${destination.path}/$i.page']);
      final entries = await all(); entries.removeWhere((e) => e.chapterId == item.chapterId); entries.insert(0, saved);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key, jsonEncode(entries.map((e) => e.toJson()).toList()))) throw const FileSystemException('Gagal menyimpan indeks unduhan');
    } catch (_) { if (await temp.exists()) await temp.delete(recursive: true); if (moved && await destination.exists()) await destination.delete(recursive: true); rethrow; }
  }
}
class _Cancelled implements Exception { const _Cancelled(); }

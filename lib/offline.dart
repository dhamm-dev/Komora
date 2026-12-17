import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cache.dart';
import 'chapters.dart';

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
  OfflineManager._() : _testRoot = null, _pagesOverride = null, _imageOverride = null, _freeOverride = null;
  @visibleForTesting
  OfflineManager.forTesting({required Directory root, required Future<List<Uri>> Function(String) pages,
      required Future<File> Function(Uri) image, required Future<int?> Function() freeBytes})
      : _testRoot = root, _pagesOverride = pages, _imageOverride = image, _freeOverride = freeBytes;
  static final instance = OfflineManager._();
  static const _key = 'offline_chapters_v1';
  static const _channel = MethodChannel('dev.dhamm.komora/updates');
  final Directory? _testRoot;
  final Future<List<Uri>> Function(String)? _pagesOverride;
  final Future<File> Function(Uri)? _imageOverride;
  final Future<int?> Function()? _freeOverride;
  bool running = false, _cancelled = false;
  int done = 0, total = 0;
  String status = '';
  List<OfflineChapter> remaining = [];

  Future<Directory> _root() async => _testRoot != null ? _testRoot.create(recursive: true) : Directory('${(await getApplicationDocumentsDirectory()).path}/komora-downloads').create(recursive: true);
  Future<List<OfflineChapter>> all() async {
    final prefs = await SharedPreferences.getInstance();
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
  void cancel() { _cancelled = true; status = 'Menghentikan unduhan...'; notifyListeners(); }
  Future<void> retry() => start(List.of(remaining));
  Future<void> start(List<OfflineChapter> selection) async {
    if (running || selection.isEmpty) return;
    remaining = List.of(selection); total = remaining.length; done = 0; _cancelled = false; running = true; status = 'Menyiapkan unduhan...'; notifyListeners();
    try {
      while (remaining.isNotEmpty && !_cancelled) {
        final item = remaining.first;
        if (await pages(item.chapterId) == null) await _download(item);
        remaining.removeAt(0); done++; notifyListeners();
      }
      status = _cancelled ? 'Unduhan dihentikan. Chapter yang selesai tetap tersimpan.' : 'Unduhan selesai.';
    } on _Cancelled { status = 'Unduhan dihentikan. Chapter yang selesai tetap tersimpan.'; }
    on NoStorageSpace { status = 'Ruang penyimpanan tidak cukup. Kosongkan ruang lalu coba lagi.'; }
    on FileSystemException catch (e) {
      status = e.osError?.errorCode == 28 ? 'Ruang penyimpanan tidak cukup. Kosongkan ruang lalu coba lagi.' : 'Gagal menyimpan chapter. Coba lagi.';
    } catch (_) { status = 'Unduhan gagal. Periksa koneksi lalu coba lagi.'; }
    finally { running = false; notifyListeners(); }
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
        final uri = urls[i];
        final cached = await (_imageOverride?.call(uri) ?? KomoraCache.instance.get(uri, headers: uri.host == 'cdn.shinigami.gg' ? {} : {'Referer': 'https://komikindo.sh/'}));
        final length = await cached.length();
        int? available;
        try { available = _freeOverride != null ? await _freeOverride() : await _channel.invokeMethod<int>('freeBytes'); } catch (_) { /* File writes still report storage errors. */ }
        if (available != null && available < length + 1024 * 1024) throw NoStorageSpace();
        await cached.copy('${temp.path}/$i.page');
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

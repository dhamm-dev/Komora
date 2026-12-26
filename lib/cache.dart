import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'mora_loading.dart';

class KomoraCache {
  KomoraCache._(this._folder) : _testDirectory = null, _downloadOverride = null, _limit = maxBytes;
  @visibleForTesting
  KomoraCache.forTesting(Directory directory, {required int limit, required Future<Uint8List> Function(Uri) download})
      : _folder = 'komora-cache', _testDirectory = directory, _downloadOverride = download, _limit = limit; // ignore: prefer_initializing_formals
  static final instance = KomoraCache._('komora-cache');
  static final downloadCache = KomoraCache._('komora-download-cache');
  static const maxBytes = 300 * 1000 * 1000;
  static const maxItemBytes = 35 * 1024 * 1024;
  final Directory? _testDirectory;
  final Future<Uint8List> Function(Uri)? _downloadOverride;
  final int _limit;
  final String _folder;
  Future<void> _writeLock = Future.value();
  final Map<String, Future<File>> _pending = {};
  final Map<Object, Set<Uri>> _readerProtection = {};
  final Queue<Completer<void>> _waiting = Queue();
  int _active = 0;
  Future<void> _acquire() async {
    if (_active < 3) { _active++; return; }
    final waiter = Completer<void>(); _waiting.add(waiter); await waiter.future;
  }
  void _release() { if (_waiting.isNotEmpty) { _waiting.removeFirst().complete(); } else { _active--; } }

  Future<Directory> _directory() async {
    if (_testDirectory != null) return _testDirectory.create(recursive: true);
    final base = await getTemporaryDirectory();
    return Directory('${base.path}/$_folder').create(recursive: true);
  }
  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _writeLock.then((_) => action());
    _writeLock = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
  Future<List<File>> _files() async => (await (await _directory()).list().toList()).whereType<File>().where((f) => f.path.endsWith('.cache')).toList();
  File _expiry(File file) => File('${file.path}.expiry');
  Future<void> _deleteEntry(File file) async {
    if (await file.exists()) await file.delete();
    final expiry = _expiry(file);
    if (await expiry.exists()) await expiry.delete();
  }
  Future<void> pruneExpired() => _locked(() async {
    final now = DateTime.now();
    for (final file in await _files()) {
      try {
        final expiry = _expiry(file);
        final value = await expiry.exists() ? int.tryParse(await expiry.readAsString()) : null;
        final deadline = value == null
          ? (await file.stat()).modified.add(const Duration(days: 7))
          : DateTime.fromMillisecondsSinceEpoch(value);
        if (!now.isBefore(deadline)) await _deleteEntry(file);
      } on FileSystemException { /* An evicted entry can disappear between operations. */ }
    }
  });
  Future<int> size() => _locked(() async {
    var total = 0;
    for (final file in await _files()) { if (await file.exists()) total += await file.length(); }
    return total;
  });
  Future<void> clear() => _locked(() async {
    for (final file in await _files()) { await _deleteEntry(file); }
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });
  Future<void> remove(Uri uri, {Map<String, String> headers = const {}}) => _locked(() async {
    final key = sha256.convert(utf8.encode('${uri.toString()}|${headers.entries.map((e) => '${e.key}:${e.value}').join('|')}')).toString();
    final file = File('${(await _directory()).path}/$key.cache');
    await _deleteEntry(file);
    PaintingBinding.instance.imageCache.clear();
  });
  void protectReaderImages(Object owner, Iterable<Uri> uris) {
    _readerProtection[owner] = uris.where((uri) => uri.scheme == 'https').toSet();
  }
  void releaseReaderImages(Object owner) { _readerProtection.remove(owner); }
  bool _isProtected(Uri uri) => _readerProtection.values.any((uris) => uris.contains(uri));
  /// Removes one cached image without clearing the global image cache.
  /// Returns false when a fetch is still active or the caller no longer permits removal.
  Future<bool> removeImageIfIdle(Uri uri, {bool Function()? stillAllowed, bool evictMemory = true}) async {
    if (uri.scheme != 'https') return true;
    final headers = comicImageHeaders(uri);
    final key = sha256.convert(utf8.encode('${uri.toString()}|${headers.entries.map((e) => '${e.key}:${e.value}').join('|')}')).toString();
    return _locked(() async {
      bool allowed() => !_pending.containsKey(key) && !_isProtected(uri) && (stillAllowed == null || stillAllowed());
      if (!allowed()) return false;
      final file = File('${(await _directory()).path}/$key.cache');
      if (await file.exists()) {
        if (!allowed()) return false;
        await file.delete();
      }
      final expiry = _expiry(file);
      if (await expiry.exists()) await expiry.delete();
      if (evictMemory) await FileImage(file).evict();
      return true;
    });
  }
  Future<File> get(Uri uri, {Duration ttl = const Duration(days: 7), Map<String, String> headers = const {}}) {
    final key = sha256.convert(utf8.encode('${uri.toString()}|${headers.entries.map((e) => '${e.key}:${e.value}').join('|')}')).toString();
    return _pending.putIfAbsent(key, () {
      final task = _fetch(uri, key, ttl, headers);
      task.whenComplete(() => _pending.remove(key)).ignore();
      return task;
    });
  }
  Future<File> _fetch(Uri uri, String key, Duration ttl, Map<String, String> headers) async {
    if (uri.scheme != 'https') throw const FormatException('URL tidak aman');
    final dir = await _directory(); final file = File('${dir.path}/$key.cache');
    final cached = await _locked(() async {
      if (!await file.exists()) return false;
      final stat = await file.stat();
      if (DateTime.now().difference(stat.modified) > ttl) { await _deleteEntry(file); return false; }
      await file.setLastAccessed(DateTime.now()); return true;
    });
    if (cached) return file;
    await _acquire();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      Uint8List data;
      if (_downloadOverride != null) {
        data = await _downloadOverride(uri);
      } else {
        final request = await client.getUrl(uri);
        headers.forEach(request.headers.set);
        final response = await request.close().timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
        final bytes = BytesBuilder(copy: false); var length = 0;
        await for (final chunk in response.timeout(const Duration(seconds: 30))) {
          length += chunk.length; if (length > maxItemBytes) throw const FormatException('Gambar terlalu besar');
          bytes.add(chunk);
        }
        data = bytes.takeBytes();
      }
      if (data.length > _limit || data.length > maxItemBytes) throw const FormatException('Data terlalu besar untuk cache');
      return await _locked(() async {
        final files = await _files();
        final entries = <(File, FileStat)>[];
        var used = 0;
        for (final item in files) { final stat = await item.stat(); if (stat.type == FileSystemEntityType.file) { used += stat.size; entries.add((item, stat)); } }
        entries.sort((a, b) => a.$2.accessed.compareTo(b.$2.accessed));
        for (final entry in entries) {
          if (used + data.length <= _limit) break;
          if (await entry.$1.exists()) { await _deleteEntry(entry.$1); used -= entry.$2.size; }
        }
        try {
          await file.writeAsBytes(data, flush: true);
          await _expiry(file).writeAsString('${DateTime.now().add(ttl).millisecondsSinceEpoch}', flush: true);
        }
        catch (_) { await _deleteEntry(file); rethrow; }
        return file;
      });
    } finally { client.close(force: true); _release(); }
  }
}

class CachedComicImage extends StatefulWidget {
  const CachedComicImage({super.key, required this.url, this.fit = BoxFit.cover, this.alignment = Alignment.center, this.semanticLabel, this.onLoaded, this.foregroundColor, this.errorWidget});
  final String url;
  final BoxFit fit;
  final Alignment alignment;
  final String? semanticLabel;
  final VoidCallback? onLoaded;
  final Color? foregroundColor;
  final Widget? errorWidget;
  @override State<CachedComicImage> createState() => _CachedComicImageState();
}
Map<String, String> comicImageHeaders(Uri uri) {
  if (uri.host == 'cdn.shinigami.gg') return {};
  if (uri.host == 'webtoon-phinf.pstatic.net' || uri.host == 'swebtoon-phinf.pstatic.net') return {'Referer': 'https://www.webtoons.com/'};
  return {'Referer': 'https://komikindo.lat/'};
}
class _CachedComicImageState extends State<CachedComicImage> {
  late Future<File> file;
  bool reported = false;
  Future<File> load() {
    final uri = Uri.parse(widget.url);
    if (uri.scheme == 'file') return Future.value(File.fromUri(uri));
    return KomoraCache.instance.get(uri, headers: comicImageHeaders(uri));
  }
  Future<void> retry() async {
    final uri = Uri.parse(widget.url);
    if (uri.scheme == 'file') { if (mounted) setState(() { reported = false; file = load(); }); return; }
    final headers = comicImageHeaders(uri);
    await KomoraCache.instance.remove(uri, headers: headers);
    if (mounted) setState(() { reported = false; file = load(); });
  }
  @override void initState() { super.initState(); file = load(); }
  @override void didUpdateWidget(CachedComicImage old) { super.didUpdateWidget(old); if (old.url != widget.url) { reported = false; file = load(); } }
  @override Widget build(BuildContext context) => FutureBuilder<File>(future: file, builder: (context, snapshot) {
    if (snapshot.hasError) return widget.errorWidget ?? SizedBox(height: 180, child: Center(child: TextButton(style: TextButton.styleFrom(foregroundColor: widget.foregroundColor), onPressed: retry, child: const Text('Coba lagi'))));
    if (!snapshot.hasData) return SizedBox(height: 180, child: Center(child: MoraLoading(size: 55, color: widget.foregroundColor)));
    return Image.file(snapshot.data!, fit: widget.fit, alignment: widget.alignment, width: double.infinity, semanticLabel: widget.semanticLabel,
      frameBuilder: (context, child, frame, sync) {
        if ((frame != null || sync) && !reported) { reported = true; WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) widget.onLoaded?.call(); }); }
        return child;
      }, errorBuilder: (_, _, _) => widget.errorWidget ?? SizedBox(height: 180, child: Center(child: TextButton(style: TextButton.styleFrom(foregroundColor: widget.foregroundColor), onPressed: retry, child: const Text('Gambar gagal. Coba lagi')))));
  });
}

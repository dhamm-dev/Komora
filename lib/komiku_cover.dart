import 'dart:async';
import 'dart:collection';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'cache.dart';
import 'komiku.dart';

class KomikuCoverResolver {
  KomikuCoverResolver(this.fetch);
  final Future<String?> Function(String id) fetch;
  final _pending = <String, Future<String?>>{};
  final _cached = <String, (String?, DateTime)>{};
  final _queue = Queue<Completer<void>>();
  int _active = 0;

  Future<String?> resolve(String id) {
    final cached = _cached.remove(id);
    if (cached != null && DateTime.now().difference(cached.$2) < const Duration(minutes: 15)) {
      _cached[id] = cached;
      return Future.value(cached.$1);
    }
    return _pending.putIfAbsent(id, () {
      final task = _load(id);
      task.whenComplete(() => _pending.remove(id)).ignore();
      return task;
    });
  }

  Future<String?> _load(String id) async {
    if (_active >= 2) {
      final waiter = Completer<void>();
      _queue.add(waiter);
      await waiter.future;
    } else {
      _active++;
    }
    String? result;
    try { result = await fetch(id); } catch (_) { /* Keep the catalog cover. */ }
    finally {
      if (_queue.isNotEmpty) { _queue.removeFirst().complete(); } else { _active--; }
    }
    _cached[id] = (result, DateTime.now());
    if (_cached.length > 200) _cached.remove(_cached.keys.first);
    return result;
  }
}

final komikuCoverResolver = KomikuCoverResolver((id) async {
  final data = (await Komiku().details(id))['data'] as Map<String, dynamic>;
  return data['cover_url'] as String?;
});

class KomikuCover extends StatefulWidget {
  const KomikuCover({super.key, required this.id, required this.url});
  final String id, url;
  @override State<KomikuCover> createState() => _KomikuCoverState();
}

class _KomikuCoverState extends State<KomikuCover> {
  late Future<String?> portrait;
  @override void initState() { super.initState(); portrait = komikuCoverResolver.resolve(widget.id); }
  @override void didUpdateWidget(KomikuCover old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) portrait = komikuCoverResolver.resolve(widget.id);
  }
  @override Widget build(BuildContext context) {
    const placeholder = ColoredBox(color: Color(0xff513a30), child: Center(child: Icon(Icons.menu_book, color: Colors.white70)));
    Widget fallback() => widget.url.startsWith('https://')
        ? CachedComicImage(url: widget.url, fit: BoxFit.contain, errorWidget: placeholder)
        : placeholder;
    return ColoredBox(color: const Color(0xff513a30), child: FutureBuilder<String?>(future: portrait, builder: (context, snapshot) {
      final url = snapshot.data;
      if (url == null || url == widget.url) return fallback();
      return CachedComicImage(url: url, fit: BoxFit.contain, errorWidget: fallback());
    }));
  }
}

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'cache.dart';

/// Tracks one reader session. Downloaded file:// pages are never cache entries.
class ChapterCacheSession {
  ChapterCacheSession({KomoraCache? cache, this.idleDelay = const Duration(milliseconds: 400),
    this.betweenPages = const Duration(milliseconds: 40)}) : _cache = cache ?? KomoraCache.instance;
  final KomoraCache _cache;
  final Duration idleDelay, betweenPages;
  final Map<String, Set<Uri>> _chapters = {};
  final Map<String, Set<Uri>> _remaining = {};
  final Set<String> _finished = {};
  final Set<String> _cleaned = {};
  final Object _protectionOwner = Object();
  Set<Uri> _active = {};
  String? _current, _previous;
  Object? _owner;
  bool _closed = false, _dirty = false, _scrolling = false, _retryBusy = false;
  Timer? _timer;
  Future<void>? _running;

  void register(String id, Iterable<Uri> pages) {
    if (id.isEmpty) return;
    _chapters[id] = pages.toSet();
    _syncProtection();
  }

  void attach(Object owner, String id, Iterable<Uri> pages) {
    _owner = owner;
    _scrolling = false;
    visit(id, pages);
  }

  void detach(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _scrolling = false;
    _active = {};
    _syncProtection();
    _schedule();
  }

  void visit(String id, Iterable<Uri> pages, {String? previousChapterId}) {
    if (_closed || id.isEmpty) return;
    register(id, pages);
    if (_current == id) return;
    _previous = previousChapterId ?? _current;
    _current = id;
    if (_finished.contains(id)) {
      _cleaned.remove(id);
      _remaining[id] = Set.of(_chapters[id]!);
    }
    _syncProtection();
    _schedule();
  }

  void setActive(Object owner, Iterable<Uri> pages) {
    if (_closed || !identical(_owner, owner)) return;
    final next = pages.toSet();
    if (setEquals(next, _active)) return;
    _active = next;
    _syncProtection();
    _schedule();
  }

  void setScrolling(Object owner, bool value) {
    if (_closed || !identical(_owner, owner) || _scrolling == value) return;
    _scrolling = value;
    if (!value) _schedule();
  }

  void markFinished(String id) {
    if (id.isEmpty || !_chapters.containsKey(id) || !_finished.add(id)) return;
    _remaining[id] = Set.of(_chapters[id]!);
    _syncProtection();
    _schedule();
  }

  /// Call when the reader route exits, not when it switches to another chapter.
  void close() {
    if (_closed) return;
    _closed = true;
    _active = {};
    _owner = null;
    _cache.releaseReaderImages(_protectionOwner);
    _schedule();
  }

  bool _eligible(String id) => _finished.contains(id) &&
      (_closed || (id != _current && id != _previous));

  void _syncProtection() {
    if (_closed) return;
    _cache.protectReaderImages(_protectionOwner, {
      ..._active,
      for (final entry in _chapters.entries) if (!_eligible(entry.key)) ...entry.value,
    });
  }

  bool _allowed(String id, Uri uri) {
    if ((!_closed && _scrolling) || !_eligible(id) || _active.contains(uri)) return false;
    for (final entry in _chapters.entries) {
      if (entry.key != id && !_eligible(entry.key) && entry.value.contains(uri)) return false;
    }
    return true;
  }

  void _schedule({Duration? delay}) {
    _dirty = true;
    if (_running != null) return;
    _timer?.cancel();
    _timer = Timer(delay ?? idleDelay, () { _timer = null; unawaited(_run()); });
  }

  Future<void> _run() {
    if (_running != null) return _running!;
    final task = _clean();
    _running = task;
    task.whenComplete(() {
      _running = null;
      if (_dirty) _schedule(delay: _retryBusy ? const Duration(seconds: 2) : null);
    }).ignore();
    return task;
  }

  Future<void> _clean() async {
    _dirty = false;
    _retryBusy = false;
    var retryBusy = false;
    for (final id in List<String>.of(_finished)) {
      if (!_eligible(id) || _cleaned.contains(id)) continue;
      final remaining = _remaining[id];
      if (remaining == null) continue;
      for (final uri in List<Uri>.of(remaining)) {
        if (!_allowed(id, uri)) continue;
        try {
          final removed = await _cache.removeImageIfIdle(uri, stillAllowed: () => _allowed(id, uri));
          if (removed && _allowed(id, uri)) { remaining.remove(uri); }
          else if (_allowed(id, uri)) { retryBusy = true; }
        } catch (_) { /* A failed deletion must not interrupt reading. */ }
        if (betweenPages > Duration.zero) await Future<void>.delayed(betweenPages);
      }
      if (remaining.isEmpty && _eligible(id)) _cleaned.add(id);
    }
    if (retryBusy) { _retryBusy = true; _dirty = true; }
  }

  @visibleForTesting
  Future<void> flushForTesting() async {
    _timer?.cancel(); _timer = null;
    await _run();
    _timer?.cancel(); _timer = null;
  }
}

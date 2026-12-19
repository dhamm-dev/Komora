import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/cache.dart';

void main() {
  test('pruning removes expired cache without touching unrelated files', () async {
    final dir = await Directory.systemTemp.createTemp('komora-cache-expiry-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1, 2]));
      final expired = await cache.get(Uri.https('example.com', '/expired'), ttl: Duration.zero);
      final fresh = await cache.get(Uri.https('example.com', '/fresh'), ttl: const Duration(days: 1));
      final other = File('${dir.path}/offline.data'); await other.writeAsString('keep');
      await cache.pruneExpired();
      expect(await expired.exists(), isFalse);
      expect(await fresh.exists(), isTrue);
      expect(await other.exists(), isTrue);
    } finally { await dir.delete(recursive: true); }
  });
  test('cache respects size limit and evicts least recently used files', () async {
    final dir = await Directory.systemTemp.createTemp('komora-cache-test-');
    try {
      var requests = 0;
      final cache = KomoraCache.forTesting(dir, limit: 12, download: (uri) async { requests++; return Uint8List.fromList([1, 2, 3, 4, 5, 6]); });
      final a = await cache.get(Uri.https('example.com', '/a'));
      final b = await cache.get(Uri.https('example.com', '/b'));
      await a.setLastAccessed(DateTime.now().subtract(const Duration(days: 2)));
      await b.setLastAccessed(DateTime.now().subtract(const Duration(days: 1)));
      await cache.get(Uri.https('example.com', '/c'));
      expect(await cache.size(), 12);
      expect(await a.exists(), isFalse);
      expect(await b.exists(), isTrue);
      await cache.get(Uri.https('example.com', '/b'));
      expect(requests, 3);
    } finally { await dir.delete(recursive: true); }
  });
}

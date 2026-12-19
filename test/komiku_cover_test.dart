import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komiku_cover.dart';

void main() {
  test('permintaan cover digabung dan dibatasi dua sekaligus', () async {
    final requests = <String>[];
    final gates = <String, Completer<String?>>{};
    final resolver = KomikuCoverResolver((id) {
      requests.add(id);
      return (gates[id] = Completer<String?>()).future;
    });
    final a = resolver.resolve('a');
    final duplicate = resolver.resolve('a');
    final b = resolver.resolve('b');
    final c = resolver.resolve('c');
    expect(requests, ['a', 'b']);
    gates['a']!.complete('cover-a');
    expect(await a, 'cover-a');
    expect(await duplicate, 'cover-a');
    await Future<void>.delayed(Duration.zero);
    expect(requests, ['a', 'b', 'c']);
    gates['b']!.complete(null);
    gates['c']!.complete('cover-c');
    await Future.wait([b, c]);
    expect(await resolver.resolve('a'), 'cover-a');
    expect(requests.length, 3);
  });
}

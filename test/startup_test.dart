import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:komora/main.dart';

void main() {
  test('gagal inisialisasi notifikasi tidak meneruskan error', () async {
    var attempted = false;
    await initializeNotificationsSafely(() async {
      attempted = true;
      throw StateError('ikon tidak tersedia');
    });
    expect(attempted, isTrue);
  });
  testWidgets('inisialisasi notifikasi yang macet dibatasi waktunya', (tester) async {
    final pending = Completer<void>();
    var finished = false;
    initializeNotificationsSafely(() => pending.future).then((_) => finished = true);
    await tester.pump(const Duration(seconds: 11));
    expect(finished, isTrue);
  });
}

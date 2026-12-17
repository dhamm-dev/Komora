import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('riwayat lama bisa dibaca dan progres per chapter tersimpan', () async {
    SharedPreferences.setMockInitialValues({'reading_history_v1': '[{"id":"a","title":"Judul","cover":"","chapterId":"c1","chapterLabel":"Chapter 1","page":0,"finished":[]}]'});
    final old = (await ReadingStore.all()).single;
    expect(old.chapterProgress, isEmpty);
    old.chapterProgress['c1'] = 42;
    old.chapterProgress['c2'] = 10;
    await ReadingStore.save(old);
    final restored = (await ReadingStore.all()).single;
    expect(restored.chapterProgress, {'c1': 42, 'c2': 10});
  });
  test(
    'progress decreases when new chapters appear and ignores removed chapters',
    () {
      expect(readingPercentage({'a', 'b'}, {'a', 'b'}), 100);
      expect(readingPercentage({'a', 'b'}, {'a', 'b', 'c', 'd'}), 50);
      expect(readingPercentage({'a', 'missing'}, {'a', 'b'}), 50);
      expect(readingPercentage({'a'}, {}), 0);
    },
  );
}

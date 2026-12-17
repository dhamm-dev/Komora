import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:komora/backup.dart';
import 'package:komora/chapters.dart';

ReadingRecord record(String id, int page) => ReadingRecord(
  id: id,
  title: 'Contoh',
  cover: '',
  chapterId: 'ch',
  chapterLabel: 'Chapter 1',
  page: page,
  finished: {'ch'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('backup round trip mempertahankan sumber dan progres', () {
    final restored = ReadingBackup.decode(
      ReadingBackup.encode([record('komikindo:/komik/a/', 4)]),
    );
    expect(restored.single.id, 'komikindo:/komik/a/');
    expect(restored.single.page, 4);
    expect(restored.single.finished, {'ch'});
  });
  test('backup baru menyimpan favorit dan backup lama tidak menggantinya', () async {
    SharedPreferences.setMockInitialValues({});
    const favorite = FavoriteComic(id: 'a', title: 'Judul', cover: '', description: '');
    await FavoriteStore.set(favorite, true);
    final old = ReadingBackup.encode([record('a', 1)]);
    expect(ReadingBackup.decodeFavorites(old), isNull);
    final updated = ReadingBackup.encode([record('a', 1)], favorites: await FavoriteStore.all());
    expect(ReadingBackup.decodeFavorites(updated)!.single.id, 'a');
    await FavoriteStore.restore([const FavoriteComic(id: 'b', title: 'Baru', cover: '', description: '')], replace: false);
    expect((await FavoriteStore.all()).map((f) => f.id), ['b', 'a']);
  });
  test('data salah dan ID duplikat ditolak sebelum pemulihan', () {
    expect(
      () => ReadingBackup.decode(
        utf8.encode('{"format":"komora-history","version":1,"records":[{}]}'),
      ),
      throwsFormatException,
    );
    expect(
      () => ReadingBackup.decode(
        ReadingBackup.encode([record('a', 1), record('a', 2)]),
      ),
      throwsFormatException,
    );
  });
  test('progress per chapter disimpan dalam backup', () {
    final r = record('komik', 3);
    r.chapterProgress['ch'] = 42;
    expect(ReadingBackup.decode(ReadingBackup.encode([r])).single.chapterProgress['ch'], 42);
  });
  test('gabungkan dan ganti riwayat sesuai pilihan', () async {
    SharedPreferences.setMockInitialValues({});
    await ReadingStore.save(record('lama', 1));
    await ReadingStore.restore([record('baru', 2)], replace: false);
    expect((await ReadingStore.all()).map((r) => r.id), ['baru', 'lama']);
    await ReadingStore.restore([record('ganti', 3)], replace: true);
    expect((await ReadingStore.all()).map((r) => r.id), ['ganti']);
  });
}

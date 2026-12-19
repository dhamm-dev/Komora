import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:komora/offline.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('sumber lama tetap membaca unduhan lokal dan menolak chapter online', () async {
    final dir = await Directory.systemTemp.createTemp('komora-legacy-');
    try {
      final page = File('${dir.path}/page')..writeAsBytesSync([1, 2, 3]);
      final item = OfflineChapter(comicId: 'komiku:/manga/a/', comicTitle: 'A', cover: '', description: '',
        chapterId: 'komiku:/a-chapter-1/', chapterLabel: 'Chapter 1', number: 1, paths: [page.path]);
      SharedPreferences.setMockInitialValues({'offline_chapters_v1': jsonEncode([item.toJson()])});
      final api = ChapterApi();
      expect((await api.list(item.comicId)).single.id, item.chapterId);
      expect((await api.pages(item.chapterId)).single, page.uri);
      await expectLater(api.pages('komiku:/a-chapter-2/'), throwsFormatException);
      expect((await OfflineManager.instance.all()).single.comicId, item.comicId);
    } finally { await dir.delete(recursive: true); }
  });
}

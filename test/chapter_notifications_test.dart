import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapter_notifications.dart';
import 'package:komora/chapters.dart';

void main() {
  const chapters = [ChapterData('3', 3, ''), ChapterData('2', 2, ''), ChapterData('1', 1, '')];
  test('first successful observation is a baseline without notifications', () {
    expect(newFavoriteChapters(chapters, null), isEmpty);
  });
  test('each unseen chapter is reported once even with duplicate source entries', () {
    final result = newFavoriteChapters([...chapters, chapters.first], {'1'});
    expect(result.map((chapter) => chapter.id), ['3', '2']);
    expect(newFavoriteChapters(chapters, {'1', '2', '3'}), isEmpty);
  });
  test('baselines are distinct for source and comic', () {
    expect(chapterBaselineKey('123'), isNot(chapterBaselineKey('komikindo:123')));
    expect(chapterBaselineKey('123'), chapterBaselineKey('123'));
  });
}

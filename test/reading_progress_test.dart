import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';

void main() {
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

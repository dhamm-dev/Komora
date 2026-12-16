import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('favorit tersimpan, tidak duplikat, dan dapat dihapus', () async {
    SharedPreferences.setMockInitialValues({});
    const comic = FavoriteComic(id: '1', title: 'Contoh', cover: '', description: '');
    await FavoriteStore.set(comic, true);
    await FavoriteStore.set(comic, true);
    expect((await FavoriteStore.all()).map((item) => item.id), ['1']);
    await FavoriteStore.set(comic, false);
    expect(await FavoriteStore.all(), isEmpty);
  });
}

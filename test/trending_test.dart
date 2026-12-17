import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/dashboard.dart';

Manga manga(String id) => Manga(id: id, title: id, cover: '', banner: '', description: '');

void main() {
  test('data lama tetap ada saat memuat, dan cache dipakai saat kembali', () async {
    final requests = <String>[];
    final weekly = Completer<List<Manga>>();
    final controller = TrendingController(load: (period) { requests.add(period); return period == 'daily' ? Future.value([manga('hari')]) : weekly.future; });
    await controller.select('daily');
    final pending = controller.select('weekly');
    expect(controller.items!.single.id, 'hari'); expect(controller.loading, isTrue);
    weekly.complete([manga('minggu')]); await pending;
    expect(controller.items!.single.id, 'minggu');
    await controller.select('daily');
    expect(controller.items!.single.id, 'hari'); expect(requests, ['daily', 'weekly']);
    controller.dispose();
  });
  test('gagal mempertahankan data lama dan pilihan ulang mengulang permintaan', () async {
    var calls = 0;
    final controller = TrendingController(load: (period) async { calls++; if (period == 'weekly' && calls == 2) throw StateError('offline'); return [manga(period)]; });
    await controller.select('daily'); await controller.select('weekly');
    expect(controller.failed, isTrue); expect(controller.shown, 'daily');
    await controller.select('weekly', force: true);
    expect(controller.items!.single.id, 'weekly'); expect(controller.failed, isFalse);
    controller.dispose();
  });
  test('hasil terlambat tidak menimpa periode yang terakhir dipilih', () async {
    final weekly = Completer<List<Manga>>();
    final controller = TrendingController(load: (period) => period == 'weekly' ? weekly.future : Future.value([manga('daily')]));
    await controller.select('daily');
    final pending = controller.select('weekly');
    await controller.select('daily'); weekly.complete([manga('weekly')]); await pending;
    expect(controller.shown, 'daily'); expect(controller.items!.single.id, 'daily');
    controller.dispose();
  });
}

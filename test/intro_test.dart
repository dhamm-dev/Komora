import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/intro.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class FakeVideo extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>.broadcast();
  bool played = false, fail = false;
  @override Future<void> init() async {}
  @override Future<int?> createWithOptions(VideoCreationOptions options) async {
    if (fail) throw StateError('video gagal');
    return 1;
  }
  @override Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;
  @override Future<void> setLooping(int playerId, bool looping) async {}
  @override Future<void> setVolume(int playerId, double volume) async {}
  @override Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override Future<void> play(int playerId) async { played = true; }
  @override Future<void> pause(int playerId) async {}
  @override Future<void> seekTo(int playerId, Duration position) async {}
  @override Future<void> dispose(int playerId) async {}
  @override Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override Widget buildViewWithOptions(VideoViewOptions options) => const Text('Video Mora');
  void initialized() => events.add(VideoEvent(eventType: VideoEventType.initialized, duration: const Duration(milliseconds: 4200), size: const Size(1920, 1080)));
  void complete() => events.add(VideoEvent(eventType: VideoEventType.completed));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeVideo fake;
  setUp(() { fake = FakeVideo(); VideoPlayerPlatform.instance = fake; });
  tearDown(() => fake.events.close());
  Future<void> start(WidgetTester tester, {bool reduced = false}) async {
    await tester.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(disableAnimations: reduced),
      child: const KomoraIntro(child: Scaffold(key: ValueKey('home'), body: Text('Beranda siap'))))));
    await tester.pump();
  }
  testWidgets('video diputar dan berakhir menuju beranda', (tester) async {
    await start(tester); fake.initialized(); await tester.pump(); await tester.pump();
    expect(fake.played, isTrue);
    expect(find.text('Video Mora'), findsOneWidget);
    fake.complete(); await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('intro')), findsNothing);
    expect(find.text('Beranda siap'), findsOneWidget);
  });
  testWidgets('ketuk lewati tanpa menunggu video', (tester) async {
    await start(tester); fake.initialized(); await tester.pump(); await tester.pump();
    await tester.tap(find.text('Ketuk untuk melewati')); await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('intro')), findsNothing);
    expect(find.text('Beranda siap'), findsOneWidget);
  });
  testWidgets('gagal memuat video tetap masuk ke beranda', (tester) async {
    fake.fail = true; await start(tester); await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('intro')), findsNothing);
    expect(find.text('Beranda siap'), findsOneWidget);
  });
  testWidgets('video yang tidak siap tidak menahan aplikasi selamanya', (tester) async {
    await start(tester);
    await tester.pump(const Duration(seconds: 9)); await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('intro')), findsNothing);
    expect(find.text('Beranda siap'), findsOneWidget);
  });
  testWidgets('kurangi gerakan menampilkan logo statis lalu masuk', (tester) async {
    await start(tester, reduced: true);
    expect(find.byKey(const ValueKey('intro')), findsOneWidget);
    expect(fake.played, isFalse);
    await tester.pump(const Duration(milliseconds: 1000)); await tester.pump();
    expect(find.byKey(const ValueKey('intro')), findsNothing);
    expect(find.text('Beranda siap'), findsOneWidget);
  });
}

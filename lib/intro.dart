import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class KomoraIntro extends StatefulWidget {
  const KomoraIntro({super.key, required this.child});
  final Widget child;
  @override State<KomoraIntro> createState() => _KomoraIntroState();
}
class _KomoraIntroState extends State<KomoraIntro> {
  late final VideoPlayerController video;
  Timer? timeout;
  bool done = false, ready = false, started = false;
  @override void initState() {
    super.initState();
    video = VideoPlayerController.asset('assets/komora_bounce.mp4');
  }
  @override void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      timeout = Timer(const Duration(milliseconds: 900), finish);
      return;
    }
    timeout = Timer(const Duration(seconds: 8), finish);
    video.initialize().then((_) async {
      if (!mounted || done) return;
      setState(() => ready = true);
      video.addListener(onVideo);
      await video.play();
    }).catchError((_) { finish(); });
  }
  void onVideo() { if (video.value.hasError || (video.value.duration > Duration.zero && video.value.position >= video.value.duration)) finish(); }
  void finish() { if (!mounted || done) return; timeout?.cancel(); video.pause(); setState(() => done = true); }
  @override void dispose() { timeout?.cancel(); video.removeListener(onVideo); video.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 400);
    return Stack(children: [
      Positioned.fill(child: ExcludeSemantics(excluding: !done, child: IgnorePointer(ignoring: !done,
        child: AnimatedSlide(offset: done ? Offset.zero : const Offset(0, .025), duration: duration,
          child: widget.child)))),
      Positioned.fill(child: AnimatedSwitcher(duration: duration,
        child: done ? const SizedBox.shrink(key: ValueKey('intro-complete')) : Scaffold(key: const ValueKey('intro'), backgroundColor: const Color(0xfff9f1e4),
          body: GestureDetector(onTap: finish, behavior: HitTestBehavior.opaque, child: SafeArea(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Spacer(),
            Expanded(flex: 4, child: Center(child: ready
                ? AspectRatio(aspectRatio: video.value.aspectRatio, child: VideoPlayer(video))
                : Image.asset('assets/komora-wordmark.png', width: 220, semanticLabel: 'Komora'))),
            const Spacer(),
            if (!MediaQuery.disableAnimationsOf(context)) const CircularProgressIndicator(color: Color(0xff9c4f1e)), const SizedBox(height: 12),
            const Text('Menyiapkan Komora…', style: TextStyle(color: Color(0xff40251a))),
            const SizedBox(height: 8), TextButton(style: TextButton.styleFrom(foregroundColor: const Color(0xff62483a)), onPressed: finish, child: const Text('Ketuk untuk melewati')),
            const SizedBox(height: 40),
          ])))))),
    ]);
  }
}

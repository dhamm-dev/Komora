import 'package:flutter_test/flutter_test.dart';
import 'package:komora/updater.dart';

void main() {
  test('kebijakan unduh otomatis menghormati pilihan jaringan', () {
    expect(autoDownloadAllowed(enabled: false, wifiOnly: false, network: 'wifi'), isFalse);
    expect(autoDownloadAllowed(enabled: true, wifiOnly: true, network: 'wifi'), isTrue);
    expect(autoDownloadAllowed(enabled: true, wifiOnly: true, network: 'mobile'), isFalse);
    expect(autoDownloadAllowed(enabled: true, wifiOnly: false, network: 'mobile'), isTrue);
    expect(autoDownloadAllowed(enabled: true, wifiOnly: false, network: 'none'), isFalse);
  });
  test('membandingkan versi numerik dan menolak versi tidak valid', () {
    expect(newerVersion('v1.10.0', '1.9.5'), isTrue);
    expect(newerVersion('v2.0.0', '1.99.99'), isTrue);
    expect(newerVersion('v1.0.0', '1.0.0'), isFalse);
    expect(newerVersion('v0.9.9', '1.0.0'), isFalse);
    expect(newerVersion('v2.0.0-beta', '1.0.0'), isFalse);
    expect(newerVersion('garbage', '1.0.0'), isFalse);
  });
}

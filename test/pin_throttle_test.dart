import 'package:chirp_journal/services/vault/pin_throttle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pinWait', () {
    expect(pinWait(0), Duration.zero);
    expect(pinWait(4), Duration.zero);
    expect(pinWait(5), const Duration(seconds: 30));
    expect(pinWait(6), const Duration(seconds: 60));
    expect(pinWait(7), const Duration(seconds: 120));
    expect(pinWait(11), const Duration(seconds: 1920));
    expect(pinWait(12), const Duration(hours: 1));
    expect(pinWait(40), const Duration(hours: 1));
    expect(pinWait(1 << 30), const Duration(hours: 1));
  });
}

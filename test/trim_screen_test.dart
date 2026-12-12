import 'package:chirp_journal/screens/clips/trim_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clampStart keeps the window inside the video', () {
    expect(clampStart(-200, lengthMs: 1000, sourceMs: 3000), 0);
    expect(clampStart(2600, lengthMs: 1000, sourceMs: 3000), 2000);
    expect(clampStart(1500, lengthMs: 1000, sourceMs: 3000), 1500);
    expect(clampStart(400, lengthMs: 3000, sourceMs: 3000), 0);
  });

  testWidgets('trim window clamps to video end', (tester) async {
    var start = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: TrimWindow(
                sourceMs: 3000,
                lengthMs: 1000,
                startMs: start,
                thumbnails: const [],
                onChanged: (ms) => start = ms,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.drag(
      find.byKey(const ValueKey('trim-window')),
      const Offset(600, 0),
    );
    await tester.pump();
    expect(start, 2000);
  });
}

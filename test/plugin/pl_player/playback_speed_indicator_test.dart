import 'package:PiliPlus/plugin/pl_player/widgets/playback_speed_indicator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the current speed and resets it when tapped', (
    tester,
  ) async {
    var videoTaps = 0;
    var speed = 0.5;

    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => videoTaps++,
            ),
            Center(
              child: StatefulBuilder(
                builder: (context, setState) => PlaybackSpeedIndicator(
                  speed: speed,
                  lockProgress: 0.0,
                  onReset: () => setState(() => speed = 1.0),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final indicator = find.text('0.5x');
    expect(indicator, findsOneWidget);

    final position = tester.getCenter(indicator);
    await tester.tapAt(position);
    await tester.pump();
    expect(speed, 1.0);
    expect(videoTaps, 0);

    await tester.tapAt(position);
    expect(videoTaps, 1);
    await tester.pumpAndSettle();
    expect(indicator, findsNothing);
    expect(find.text('1x'), findsNothing);
  });

  testWidgets('drops the decimal for integer speeds and updates in place', (
    tester,
  ) async {
    Future<void> showSpeed(double speed) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: PlaybackSpeedIndicator(
            speed: speed,
            lockProgress: 0.0,
            onReset: () {},
          ),
        ),
      ),
    );

    await showSpeed(1.25);
    expect(find.text('1.25x'), findsOneWidget);

    await showSpeed(2.0);
    expect(find.text('2x'), findsOneWidget);
    expect(find.text('2.0x'), findsNothing);
    expect(find.text('1.25x'), findsNothing);
  });

  testWidgets('renders the ring at the current drag progress', (tester) async {
    var resets = 0;

    Future<void> showProgress(double progress) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: PlaybackSpeedIndicator(
            speed: 3.0,
            lockProgress: progress,
            onReset: () => resets++,
          ),
        ),
      ),
    );

    final ring = find.byType(CircularProgressIndicator);
    await showProgress(0.0);
    expect(ring, findsNothing);

    await showProgress(0.5);
    expect(tester.widget<CircularProgressIndicator>(ring).value, 0.5);

    await showProgress(0.25);
    expect(tester.widget<CircularProgressIndicator>(ring).value, 0.25);

    await showProgress(1.0);
    expect(tester.widget<CircularProgressIndicator>(ring).value, 1.0);
    await tester.tap(find.text('3x'));
    expect(resets, 1);
  });
}

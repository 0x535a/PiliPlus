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
          child: PlaybackSpeedIndicator(speed: speed, onReset: () {}),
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
}

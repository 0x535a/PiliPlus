import 'package:material_ui/material_ui.dart';

class PlaybackSpeedIndicator extends StatelessWidget {
  const PlaybackSpeedIndicator({
    super.key,
    required this.speed,
    required this.lockProgress,
    this.visible = true,
    required this.onReset,
  });

  static const diameter = 44.0;

  final double speed;
  final double lockProgress;
  final bool visible;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final speedText = speed.toString();
    final label = speedText.endsWith('.0')
        ? speedText.substring(0, speedText.length - 2)
        : speedText;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      layoutBuilder: (child, previousChildren) => Stack(
        alignment: Alignment.center,
        children: [
          for (final previousChild in previousChildren)
            IgnorePointer(child: previousChild),
          ?child,
        ],
      ),
      child: !visible || speed == 1.0
          ? const SizedBox.shrink(key: ValueKey(false))
          : SizedBox.square(
              dimension: diameter,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Material(
                    color: const Color(0x88000000),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onReset,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${label}x',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (lockProgress > 0)
                    IgnorePointer(
                      child: ExcludeSemantics(
                        child: CircularProgressIndicator(
                          value: lockProgress,
                          color: Colors.white,
                          backgroundColor: Colors.transparent,
                          strokeWidth: 2,
                          strokeAlign:
                              CircularProgressIndicator.strokeAlignInside,
                          strokeCap: StrokeCap.butt,
                          trackGap: 0,
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

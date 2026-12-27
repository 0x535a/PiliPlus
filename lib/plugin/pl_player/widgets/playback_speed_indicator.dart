import 'package:material_ui/material_ui.dart';

class PlaybackSpeedIndicator extends StatelessWidget {
  const PlaybackSpeedIndicator({
    super.key,
    required this.speed,
    required this.onReset,
  });

  final double speed;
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
      child: speed == 1.0
          ? const SizedBox.shrink()
          : Material(
              color: const Color(0x88000000),
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onReset,
                child: SizedBox.square(
                  dimension: 44,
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
            ),
    );
  }
}

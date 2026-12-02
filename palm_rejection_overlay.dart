import 'package:flutter/widgets.dart';
import 'package:saber/components/canvas/palm_rejection.dart';

/// Shows the measured size of the most recent touches and whether
/// [PalmRejectionFilter] accepted them. Used to pick thresholds for a
/// particular device and stylus.
///
/// Wrap in an [IgnorePointer] so it never intercepts touches.
class PalmRejectionOverlay extends StatelessWidget {
  const PalmRejectionOverlay({super.key, required this.filter});

  final PalmRejectionFilter filter;

  static const _baseStyle = TextStyle(
    fontSize: 12,
    height: 1.3,
    fontFamily: 'monospace',
    decoration: TextDecoration.none,
    fontWeight: FontWeight.normal,
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<PalmTouchRecord>>(
      valueListenable: filter.recent,
      builder: (context, records, _) {
        return DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0xCC000000),
            borderRadius: BorderRadius.all(Radius.circular(8)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Touch sizes (logical px, newest first)',
                  style: _baseStyle.copyWith(color: const Color(0xFFFFFFFF)),
                ),
                if (records.isEmpty)
                  Text(
                    'Touch the screen...',
                    style: _baseStyle.copyWith(color: const Color(0xFFBBBBBB)),
                  ),
                for (final record in records)
                  Text(
                    record.summary,
                    style: _baseStyle.copyWith(
                      color: record.verdict.isAllowed
                          ? const Color(0xFF7CFC9A)
                          : const Color(0xFFFF8A80),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

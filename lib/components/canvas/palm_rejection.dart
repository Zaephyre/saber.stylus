import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Settings for [PalmRejectionFilter].
/// All radii are in logical pixels, as reported by [PointerEvent.radiusMajor].
@immutable
class PalmRejectionConfig {
  const PalmRejectionConfig({
    required this.enabled,
    required this.palmRadius,
    required this.stylusRadius,
    required this.edgeMargin,
    required this.screenWidth,
    this.debug = false,
  });

  /// If false, every touch is allowed.
  final bool enabled;

  /// Touches with a contact radius of at least this are treated as a palm
  /// and ignored.
  final double palmRadius;

  /// Touches with a contact radius of at most this are treated as the stylus
  /// tip. While one is down, every other new touch is ignored.
  final double stylusRadius;

  /// Touches this close to the left or right edge of the screen are ignored.
  /// 0 disables the edge zone.
  final double edgeMargin;

  /// Used for the edge zone.
  final double screenWidth;

  /// Whether to record touches in [PalmRejectionFilter.recent].
  final bool debug;
}

enum PalmVerdict {
  /// Allowed: looks like a finger, or the size is unknown.
  allowed('allowed'),

  /// Allowed: looks like a stylus tip.
  allowedStylusSized('allowed (stylus-sized)'),

  /// Rejected: too close to the screen edge.
  rejectedEdge('rejected: edge'),

  /// Rejected: contact area too large.
  rejectedPalmSize('rejected: palm-sized'),

  /// Rejected: a stylus-sized touch is already down.
  rejectedStylusActive('rejected: stylus active');

  const PalmVerdict(this.label);

  final String label;

  bool get isAllowed => this == allowed || this == allowedStylusSized;
}

/// One touch-down and what the filter decided, for the debug overlay.
@immutable
class PalmTouchRecord {
  const PalmTouchRecord({
    required this.radiusMajor,
    required this.radiusMin,
    required this.size,
    required this.position,
    required this.verdict,
  });

  final double radiusMajor;
  final double radiusMin;
  final double size;
  final Offset position;
  final PalmVerdict verdict;

  String get summary =>
      'major ${radiusMajor.toStringAsFixed(1)}  '
      'minor ${radiusMin.toStringAsFixed(1)}  '
      'x ${position.dx.round()}  ${verdict.label}';
}

class _Contact {
  _Contact({required this.verdict, required this.lastSeen});

  final PalmVerdict verdict;
  Duration lastSeen;

  bool get isStylusSized => verdict == PalmVerdict.allowedStylusSized;
}

/// Decides whether a new touch should be handed to the canvas gesture
/// recognizer, or ignored as a palm.
///
/// A passive (capacitive) stylus is reported by Android as a finger
/// ([PointerDeviceKind.touch]), so the decision is based on the contact size
/// and on which other touches are already down:
///
/// 1. Touches near the left/right edges are ignored (a gripping hand).
/// 2. Touches with a large contact area are ignored (a resting palm).
/// 3. While a stylus-sized touch is down, all other new touches are ignored
///    (a palm landing after the tip).
///
/// Two finger-sized touches are both allowed, so pinch-zoom still works.
/// Only [PointerDeviceKind.touch] is ever filtered.
///
/// If the device doesn't report a contact size ([PointerEvent.radiusMajor] is
/// 0), rules 2 and 3 can't apply and only the edge rule is used.
class PalmRejectionFilter {
  PalmRejectionFilter({required this.config});

  final PalmRejectionConfig Function() config;

  /// A contact that hasn't produced an event for this long is assumed to have
  /// been lost (e.g. a missed pointer-up) so it can't block drawing forever.
  static const staleAfter = Duration(seconds: 10);

  static const _maxRecent = 8;

  final _contacts = <int, _Contact>{};

  /// The most recent touch-downs (newest first). Only filled while
  /// [PalmRejectionConfig.debug] is true.
  final recent = ValueNotifier<List<PalmTouchRecord>>(const []);

  /// Whether [event] should be given to the gesture recognizer.
  bool shouldAllow(PointerDownEvent event) => verdictFor(event).isAllowed;

  PalmVerdict verdictFor(PointerDownEvent event) {
    final existing = _contacts[event.pointer];
    if (existing != null) return existing.verdict;

    final cfg = config();
    if (!cfg.enabled || event.kind != PointerDeviceKind.touch) {
      return PalmVerdict.allowed;
    }

    _pruneStale(event.timeStamp);

    final verdict = _evaluate(event, cfg);
    if (verdict.isAllowed) {
      _contacts[event.pointer] = _Contact(
        verdict: verdict,
        lastSeen: event.timeStamp,
      );
    }
    if (cfg.debug) _record(event, verdict);
    return verdict;
  }

  PalmVerdict _evaluate(PointerDownEvent event, PalmRejectionConfig cfg) {
    final x = event.position.dx;
    if (cfg.edgeMargin > 0 &&
        (x < cfg.edgeMargin || x > cfg.screenWidth - cfg.edgeMargin)) {
      return PalmVerdict.rejectedEdge;
    }

    final radius = event.radiusMajor;
    final sizeKnown = radius > 0;

    if (sizeKnown && radius >= cfg.palmRadius) {
      return PalmVerdict.rejectedPalmSize;
    }

    if (_contacts.values.any((contact) => contact.isStylusSized)) {
      return PalmVerdict.rejectedStylusActive;
    }

    final stylusSized = sizeKnown && radius <= cfg.stylusRadius;
    return stylusSized ? PalmVerdict.allowedStylusSized : PalmVerdict.allowed;
  }

  /// Keeps the bookkeeping up to date. Call this for every pointer event that
  /// the canvas receives (including those that were rejected).
  void track(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _contacts.remove(event.pointer);
    } else if (event is PointerMoveEvent) {
      _contacts[event.pointer]?.lastSeen = event.timeStamp;
    }
  }

  /// Forgets all touches.
  void reset() => _contacts.clear();

  void _pruneStale(Duration now) {
    _contacts.removeWhere(
      (_, contact) => now - contact.lastSeen > staleAfter,
    );
  }

  void _record(PointerDownEvent event, PalmVerdict verdict) {
    final record = PalmTouchRecord(
      radiusMajor: event.radiusMajor,
      radiusMin: event.radiusMin,
      size: event.size,
      position: event.position,
      verdict: verdict,
    );
    recent.value = [record, ...recent.value].take(_maxRecent).toList();
  }

  void dispose() {
    _contacts.clear();
    recent.dispose();
  }
}

/// A [ScaleGestureRecognizer] that never sees touches rejected by
/// [palmRejection].
///
/// Because a rejected touch is never added to the recognizer, it can't start
/// a stroke, count as a second finger (which would cancel the stroke in
/// progress and start a zoom) or pan the page.
class PalmRejectingScaleGestureRecognizer extends ScaleGestureRecognizer {
  PalmRejectingScaleGestureRecognizer({super.debugOwner, this.palmRejection});

  /// Not final so that [GestureRecognizerFactoryWithHandlers] can update it
  /// when the widget rebuilds.
  PalmRejectionFilter? palmRejection;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (!super.isPointerAllowed(event)) return false;
    return palmRejection?.shouldAllow(event) ?? true;
  }
}

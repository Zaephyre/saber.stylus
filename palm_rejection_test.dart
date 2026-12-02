import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/canvas/palm_rejection.dart';

void main() {
  // Radii used by the tests (logical px).
  const stylusRadius = 10.0;
  const palmRadius = 40.0;

  var config = const PalmRejectionConfig(
    enabled: true,
    palmRadius: palmRadius,
    stylusRadius: stylusRadius,
    edgeMargin: 0,
    screenWidth: 1000,
  );
  late PalmRejectionFilter filter;

  var nextPointer = 1;
  var clock = Duration.zero;

  PointerDownEvent down({
    required double radius,
    PointerDeviceKind kind = PointerDeviceKind.touch,
    Offset position = const Offset(500, 500),
    int? pointer,
  }) {
    return PointerDownEvent(
      pointer: pointer ?? nextPointer++,
      kind: kind,
      position: position,
      radiusMajor: radius,
      radiusMin: radius,
      timeStamp: clock,
    );
  }

  PalmRejectionConfig withConfig({
    bool enabled = true,
    double edgeMargin = 0,
    bool debug = false,
  }) => PalmRejectionConfig(
    enabled: enabled,
    palmRadius: palmRadius,
    stylusRadius: stylusRadius,
    edgeMargin: edgeMargin,
    screenWidth: 1000,
    debug: debug,
  );

  setUp(() {
    nextPointer = 1;
    clock = Duration.zero;
    config = withConfig();
    filter = PalmRejectionFilter(config: () => config);
  });

  tearDown(() => filter.dispose());

  test('does nothing when disabled', () {
    config = withConfig(enabled: false);
    expect(filter.shouldAllow(down(radius: 200)), isTrue);
  });

  test('rejects a palm-sized touch', () {
    expect(
      filter.verdictFor(down(radius: 60)),
      PalmVerdict.rejectedPalmSize,
    );
  });

  test('allows a finger-sized touch', () {
    expect(filter.verdictFor(down(radius: 25)), PalmVerdict.allowed);
  });

  test('allows two fingers so pinch-zoom still works', () {
    expect(filter.shouldAllow(down(radius: 25)), isTrue);
    expect(filter.shouldAllow(down(radius: 28)), isTrue);
  });

  test('identifies a stylus-sized touch', () {
    expect(
      filter.verdictFor(down(radius: 6)),
      PalmVerdict.allowedStylusSized,
    );
  });

  test('rejects a palm that lands after the stylus tip', () {
    expect(filter.shouldAllow(down(radius: 6)), isTrue);
    // Smaller than the palm threshold, but the stylus is already down
    expect(
      filter.verdictFor(down(radius: 25)),
      PalmVerdict.rejectedStylusActive,
    );
  });

  test('allows the stylus after a palm landed first', () {
    expect(filter.shouldAllow(down(radius: 70)), isFalse);
    expect(filter.shouldAllow(down(radius: 6)), isTrue);
  });

  test('a second stylus-sized touch is rejected', () {
    expect(filter.shouldAllow(down(radius: 6)), isTrue);
    expect(filter.shouldAllow(down(radius: 7)), isFalse);
  });

  test('touches are allowed again once the stylus lifts', () {
    final stylus = down(radius: 6);
    expect(filter.shouldAllow(stylus), isTrue);
    expect(filter.shouldAllow(down(radius: 25)), isFalse);

    filter.track(PointerUpEvent(pointer: stylus.pointer, timeStamp: clock));
    expect(filter.shouldAllow(down(radius: 25)), isTrue);
  });

  test('a cancelled stylus also releases', () {
    final stylus = down(radius: 6);
    expect(filter.shouldAllow(stylus), isTrue);

    filter.track(PointerCancelEvent(pointer: stylus.pointer, timeStamp: clock));
    expect(filter.shouldAllow(down(radius: 25)), isTrue);
  });

  test('unknown size (radius 0) is allowed and never counts as stylus', () {
    expect(filter.verdictFor(down(radius: 0)), PalmVerdict.allowed);
    expect(filter.verdictFor(down(radius: 0)), PalmVerdict.allowed);
  });

  test('edge zone rejects touches near the left and right edges', () {
    config = withConfig(edgeMargin: 20);
    expect(
      filter.verdictFor(down(radius: 25, position: const Offset(5, 300))),
      PalmVerdict.rejectedEdge,
    );
    expect(
      filter.verdictFor(down(radius: 25, position: const Offset(990, 300))),
      PalmVerdict.rejectedEdge,
    );
    expect(
      filter.verdictFor(down(radius: 25, position: const Offset(500, 300))),
      PalmVerdict.allowed,
    );
  });

  test('edge zone is off when the margin is 0', () {
    expect(
      filter.shouldAllow(down(radius: 25, position: const Offset(1, 300))),
      isTrue,
    );
  });

  test('only touch input is filtered', () {
    for (final kind in [
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
      PointerDeviceKind.mouse,
    ]) {
      expect(filter.shouldAllow(down(radius: 200, kind: kind)), isTrue);
    }
  });

  test('a native stylus does not make touches count as stylus-active', () {
    expect(
      filter.shouldAllow(down(radius: 1, kind: PointerDeviceKind.stylus)),
      isTrue,
    );
    expect(filter.shouldAllow(down(radius: 25)), isTrue);
  });

  test('a lost stylus contact stops blocking after the stale timeout', () {
    expect(filter.shouldAllow(down(radius: 6)), isTrue);
    expect(filter.shouldAllow(down(radius: 25)), isFalse);

    clock += PalmRejectionFilter.staleAfter + const Duration(seconds: 1);
    expect(filter.shouldAllow(down(radius: 25)), isTrue);
  });

  test('move events keep a contact from going stale', () {
    final stylus = down(radius: 6);
    expect(filter.shouldAllow(stylus), isTrue);

    clock += const Duration(seconds: 8);
    filter.track(
      PointerMoveEvent(
        pointer: stylus.pointer,
        position: const Offset(510, 500),
        timeStamp: clock,
      ),
    );

    clock += const Duration(seconds: 8);
    expect(filter.shouldAllow(down(radius: 25)), isFalse);
  });

  test('asking twice about the same pointer gives the same answer', () {
    final stylus = down(radius: 6);
    expect(filter.shouldAllow(stylus), isTrue);
    expect(filter.shouldAllow(stylus), isTrue);
  });

  test('records touches only in debug mode', () {
    filter.shouldAllow(down(radius: 25));
    expect(filter.recent.value, isEmpty);

    config = withConfig(debug: true);
    filter.shouldAllow(down(radius: 60));
    expect(filter.recent.value, hasLength(1));
    expect(filter.recent.value.first.verdict, PalmVerdict.rejectedPalmSize);
  });

  test('the debug log keeps only the newest touches', () {
    config = withConfig(debug: true);
    for (var i = 0; i < 20; i++) {
      filter.shouldAllow(down(radius: 60));
    }
    expect(filter.recent.value.length, lessThanOrEqualTo(8));
  });
}

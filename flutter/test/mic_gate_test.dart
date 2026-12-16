import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/mic_gate.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int enabled;
  late int fallbacks;

  MicGate gate(MicOnJoin mode) => MicGate(
    mode: mode,
    openingTimeout: const Duration(seconds: 30),
    enable: () => enabled++,
    onFallback: () => fallbacks++,
  );

  setUp(() {
    enabled = 0;
    fallbacks = 0;
  });

  test('afterOpening stays off until opening_done', () {
    fakeAsync((clock) {
      final g = gate(MicOnJoin.afterOpening)
        ..roomJoined()
        ..agentJoined();
      clock.elapse(const Duration(seconds: 29));
      expect(enabled, 0);
      g.openingDone();
      expect(enabled, 1);
      clock.elapse(const Duration(minutes: 1));
      g.openingDone();
      expect(enabled, 1);
      expect(fallbacks, 0);
    });
  });

  test('afterOpening falls back after the timeout', () {
    fakeAsync((clock) {
      final g = gate(MicOnJoin.afterOpening)..agentJoined();
      clock.elapse(const Duration(seconds: 30));
      expect(enabled, 1);
      expect(fallbacks, 1);
      expect(g.isOpen, isTrue);
      g.openingDone();
      expect(enabled, 1);
    });
  });

  test('the timer starts only when the agent joins', () {
    fakeAsync((clock) {
      gate(MicOnJoin.afterOpening).roomJoined();
      clock.elapse(const Duration(minutes: 5));
      expect(enabled, 0);
    });
  });

  test('immediately opens on join', () {
    gate(MicOnJoin.immediately).roomJoined();
    expect(enabled, 1);
  });

  test('manual never opens', () {
    fakeAsync((clock) {
      gate(MicOnJoin.manual)
        ..roomJoined()
        ..agentJoined()
        ..openingDone();
      clock.elapse(const Duration(minutes: 5));
      expect(enabled, 0);
    });
  });

  test('closed never opens', () {
    fakeAsync((clock) {
      final g = gate(MicOnJoin.afterOpening)
        ..agentJoined()
        ..close();
      clock.elapse(const Duration(minutes: 5));
      g.openingDone();
      expect(enabled, 0);
    });
  });
}

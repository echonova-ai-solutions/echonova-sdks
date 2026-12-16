import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/end_once.dart';
import 'package:flutter_test/flutter_test.dart';

final _at = DateTime.utc(2026, 12, 17);

void main() {
  test('the agent reason wins and later ends are dropped', () {
    final end = EndOnce();
    final e = end.agentEnded(CallEnded(_at, reason: CallEndReason.idleTimeout));
    expect(e!.reason, CallEndReason.idleTimeout);
    expect(end.disconnected(_at), isNull);
    expect(end.agentEnded(CallEnded(_at, reason: CallEndReason.error)), isNull);
    expect(end.ended!.reason, CallEndReason.idleTimeout);
  });

  test('a disconnect after hanging up is user_left', () {
    final end = EndOnce()..hangingUp();
    expect(end.disconnected(_at)!.reason, CallEndReason.userLeft);
  });

  test('a disconnect without call_ended is disconnected', () {
    expect(EndOnce().disconnected(_at)!.reason, CallEndReason.disconnected);
  });
}

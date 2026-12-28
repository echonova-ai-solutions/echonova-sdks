// Handle errors, including a request whose response was lost.
//
// textToSpeech.generate sends an Idempotency-Key, so the SDK retries it safely
// after a lost response or a server error. If it still fails, sending it again
// with the same key returns the first result, without a second charge.
//
// Run:
//
//     ECHONOVA_API_KEY=... dart run example/error_handling.dart VOICE_ID
import 'dart:io';

import 'package:echonova_ai/echonova_ai.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run example/error_handling.dart VOICE_ID');
    exitCode = 64;
    return;
  }
  const text = 'مرحبا';
  final client = EchoNova(); // reads ECHONOVA_API_KEY
  try {
    final speech = await client.textToSpeech.generate(text, voiceId: args[0]);
    stdout.writeln('audio ready (request ${speech.requestId})');
  } on EchoNovaException catch (error) {
    exitCode = 1;
    // EchoNovaException is sealed: switch over the kinds you handle.
    switch (error) {
      case VoiceNotFoundException():
        stdout.writeln('no such voice; list the voices again');
      case InvalidRequestException(:final errorMessage, :final requestId):
        stdout.writeln('rejected: $errorMessage (request $requestId)');
      case SpendingLimitException():
        stdout.writeln('the key reached its Credit Limit; raise it in the '
            'portal');
      case InsufficientBalanceException():
        stdout.writeln('the workspace is out of credits');
      case RateLimitException(:final retryAfter):
        stdout.writeln('still rate limited after retries; try again in '
            '${retryAfter?.inSeconds ?? '?'} s');
      case APIConnectionException(:final idempotencyKey):
      case RequestInProgressException(:final idempotencyKey):
        // Retried already. Sending it again with this key returns the first
        // result, never a second charge.
        stdout.writeln('no result yet; send it again later with '
            'idempotencyKey: $idempotencyKey');
      case APIStatusException(
          :final statusCode,
          :final errorMessage,
          :final requestId,
        ):
        stdout.writeln('$statusCode $errorMessage (request $requestId)');
      default:
        rethrow;
    }
  } finally {
    client.close();
  }
}

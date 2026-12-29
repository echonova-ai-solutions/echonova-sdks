/**
 * Handle errors, including a request whose response was lost.
 *
 * textToSpeech.generate sends an Idempotency-Key, so the SDK retries it safely
 * after a lost response or a server error. If it still fails, sending it again
 * with the same key returns the first result, without a second charge.
 *
 *     ECHONOVA_API_KEY=ek_... node --experimental-strip-types examples/error-handling.ts VOICE_ID
 */

import EchoNova, {
  APIConnectionError,
  APIStatusError,
  InvalidRequestError,
  RateLimitError,
  RequestInProgressError,
  SpendingLimitError,
} from '@echonova/ai';

const [voiceId] = process.argv.slice(2);
if (!voiceId) {
  console.error('usage: node --experimental-strip-types examples/error-handling.ts VOICE_ID');
  process.exit(2);
}
const text = 'مرحبا';

const client = new EchoNova();
try {
  const speech = await client.textToSpeech.generate({ text, voiceId });
  console.log('audio:', Boolean(speech.audioUrl));
} catch (err) {
  if (err instanceof InvalidRequestError) {
    console.log(`rejected: ${err.errorMessage} (request ${err.requestId})`);
  } else if (err instanceof SpendingLimitError) {
    console.log('the key reached its Credit Limit; raise it in the portal');
  } else if (err instanceof RateLimitError) {
    console.log(`still rate limited after retries; try again in ${err.retryAfter} s`);
  } else if (err instanceof APIConnectionError || err instanceof RequestInProgressError) {
    // Retried already. Sending it again with this key returns the first result, never a second charge.
    console.log(`no result yet; send it again later with idempotencyKey: '${err.idempotencyKey}'`);
  } else if (err instanceof APIStatusError) {
    console.log(`${err.statusCode} ${err.errorMessage} (request ${err.requestId})`);
  } else {
    throw err;
  }
}

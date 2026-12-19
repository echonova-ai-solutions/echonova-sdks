/**
 * Download a signed link (`audioUrl`, `outputUrl`) without credentials.
 *
 * Links point at third-party storage, so the request carries no API key, no
 * `auth` hook headers and no default headers. Logs and errors show the link
 * without its query string, which holds the signature.
 */

import { APIConnectionError, APITimeoutError, DownloadExpiredError, ProtocolError, UsageError } from '../errors.js';
import { buildStatusError, classifyResponse } from './classifier.js';
import { abortable, attemptSignal, declaresMoreThan, failurePhase, phaseMessage, type FetchLike } from './http.js';
import type { Logger } from './logger.js';
import type { RetryPolicy } from './retry.js';
import type { Runtime } from './runtime.js';
import { nodeFs, nodePath, type FileHandleLike } from '../runtime/node.js';

export interface DownloadOptions {
  /**
   * Save to this file path (or into this directory, keeping the link's file
   * name) and resolve to the path written. Node.js, Bun and Deno only. Without
   * it, the download resolves to the bytes (at most the client's `maxResponseBytes`).
   */
  to?: string | undefined;
  /**
   * With `to` a directory: replace a file there that has the link's name. Default false: such a
   * download throws `UsageError`. A file path you name in `to` is always replaced.
   */
  overwrite?: boolean | undefined;
  signal?: AbortSignal | undefined;
  /** Give up on an attempt when no data arrives for this many milliseconds. Default 60000. */
  timeout?: number | undefined;
}

export interface DownloadContext {
  fetch: FetchLike;
  userAgent: string | null;
  policy: RetryPolicy;
  runtime: Runtime;
  logger: Logger;
  closeSignal?: AbortSignal | undefined;
  /** The largest download into memory, in bytes. */
  maxResponseBytes: number;
  /** The total time for one download, retries included, in milliseconds; null for no limit. */
  downloadTimeout: number | null;
}

const CONNECT_MS = 10_000;
const IDLE_MS = 60_000;

/** The link without its query string or fragment, which carry the signature. */
export function redactURL(url: string): string {
  try {
    const parsed = new URL(url);
    return `${parsed.origin}${parsed.pathname}`;
  } catch {
    return '<invalid url>';
  }
}

/** Where the bytes go: memory, or a temporary file renamed into place on success. */
interface Sink {
  write(chunk: Uint8Array): Promise<void>;
  reset(): Promise<void>;
  finish(): Promise<Uint8Array | string>;
  discard(): Promise<void>;
}

function memorySink(): Sink {
  let chunks: Uint8Array[] = [];
  return {
    write: async (chunk) => void chunks.push(chunk),
    reset: async () => void (chunks = []),
    finish: async () => {
      const out = new Uint8Array(chunks.reduce((n, c) => n + c.length, 0));
      let at = 0;
      for (const chunk of chunks) {
        out.set(chunk, at);
        at += chunk.length;
      }
      return out;
    },
    discard: async () => void (chunks = []),
  };
}

/**
 * The link's last path segment, decoded, as a file name. An encoded separator
 * (`..%2Fx`, `%5C..%5Cx`) must not move the file out of the directory, so only
 * the part after the last `/` or `\` is kept; anything unusable, or starting with
 * a dot, becomes "download".
 */
function fileName(url: string): string {
  let name = '';
  try {
    name = decodeURIComponent(new URL(url).pathname.split('/').pop() ?? '');
  } catch {
    // keep the default name
  }
  name = name.slice(Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\')) + 1);
  // A leading dot (a dot segment, or a hidden file such as `.npmrc`) is never the link's audio.
  if (name === '' || name.startsWith('.') || /[\u0000-\u001f\u007f]/.test(name)) return 'download';
  return name;
}

async function fileSink(to: string, url: string, overwrite: boolean): Promise<Sink> {
  const why = 'saving a download to a file';
  const fs = await nodeFs(why);
  const path = await nodePath(why);
  let target = to;
  // Only a name chosen by the link is protected; a file path the caller names is replaced as asked.
  let refuse = false;
  const stats = await fs.promises.stat(to).catch(() => null);
  if (stats?.isDirectory()) {
    target = path.join(to, fileName(url));
    refuse = !overwrite;
    // fileName() leaves no separators, so this holds; checked again in case a
    // platform's path rules differ from ours.
    if (path.dirname(path.resolve(target)) !== path.resolve(to)) {
      throw new UsageError(`the link's file name would be saved outside ${to}; pass a file path as \`to\``);
    }
  }
  const refuseExisting = async (): Promise<void> => {
    if (!refuse) return;
    const found = await fs.promises.lstat(target).then(
      () => true,
      () => false,
    );
    if (found) throw new UsageError(`${target} already exists; pass \`overwrite: true\` to replace it`);
  };
  await refuseExisting(); // before anything is sent
  const random = Array.from(crypto.getRandomValues(new Uint8Array(4)), (b) => b.toString(16).padStart(2, '0')).join('');
  const temp = path.join(path.dirname(target), `.${path.basename(target)}.${random}.part`);
  const handle: FileHandleLike = await fs.promises.open(temp, 'w');
  let open = true;
  const close = async (): Promise<void> => {
    if (open) {
      open = false;
      await handle.close();
    }
  };
  return {
    write: async (chunk) => void (await handle.write(chunk)),
    reset: () => handle.truncate(0),
    finish: async () => {
      await close();
      await refuseExisting(); // again: the file may have appeared during the download
      await fs.promises.rename(temp, target);
      return target;
    },
    discard: async () => {
      await close().catch(() => undefined);
      await fs.promises.unlink(temp).catch(() => undefined);
    },
  };
}

export async function download(ctx: DownloadContext, url: string | null | undefined, options: DownloadOptions = {}): Promise<Uint8Array | string> {
  if (!url || typeof url !== 'string') throw new UsageError('no download URL: the job has no output yet');
  const shown = redactURL(url);
  if (!/^https?:\/\//i.test(url) || shown === '<invalid url>') throw new UsageError(`not an http(s) URL: ${shown}`);
  if (ctx.closeSignal?.aborted) throw new UsageError('the client is closed; the download was not started');
  const { policy, runtime, logger, signal } = { ...ctx, signal: options.signal };
  const idle = options.timeout ?? IDLE_MS;
  const what = `download ${shown}`;
  const sink = options.to === undefined ? memorySink() : await fileSink(options.to, url, options.overwrite === true);
  const limit = options.to === undefined ? ctx.maxResponseBytes : null;
  const tooLarge = (status: number): ProtocolError =>
    new ProtocolError({
      statusCode: status,
      errorMessage:
        `${what} is larger than maxResponseBytes (${limit} bytes); ` +
        'download it to a file with `to`, or raise maxResponseBytes',
      rule: 'response_too_large',
    });
  // One deadline for the whole download, retries included.
  const total = ctx.downloadTimeout;
  const overall = new AbortController();
  let overdue = false;
  const timer =
    total === null
      ? undefined
      : setTimeout(() => {
          overdue = true;
          overall.abort(new DOMException(`the download took longer than ${total} ms`, 'TimeoutError'));
        }, total);
  const expired = (cause?: unknown): APITimeoutError =>
    new APITimeoutError(`${what} did not finish within downloadTimeout (${total} ms)`, {
      kind: 'total',
      mayHaveExecuted: false,
      cause,
    });
  const headers: Record<string, string> = { Accept: '*/*' };
  if (ctx.userAgent) headers['User-Agent'] = ctx.userAgent;

  const deadlineAt = total === null ? null : runtime.clock() + total / 1000;
  let retriesDone = 0;
  /** Waits and counts a retry; false when the wait would pass downloadTimeout (the error is raised instead). */
  const retry = async (delay: number, reason: string): Promise<boolean> => {
    if (deadlineAt !== null && runtime.clock() + delay >= deadlineAt) return false;
    logger.info(`retrying ${what} in ${delay.toFixed(2)} s (attempt ${retriesDone + 1} failed: ${reason})`);
    await runtime.sleep(delay * 1000, signal);
    retriesDone += 1;
    return true;
  };
  try {
    for (;;) {
      signal?.throwIfAborted();
      if (overdue) throw expired();
      await sink.reset();
      const attempt = attemptSignal([signal, ctx.closeSignal, overall.signal], CONNECT_MS + idle);
      const started = runtime.clock();
      let status: number;
      let response: Response;
      try {
        response = await abortable(ctx.fetch(url, { method: 'GET', headers, redirect: 'follow', signal: attempt.signal }), attempt.signal);
        status = response.status;
        if (status >= 200 && status < 300 && response.body) {
          if (limit !== null && declaresMoreThan(response, limit)) {
            void response.body.cancel().catch(() => undefined);
            throw tooLarge(status);
          }
          const reader = response.body.getReader();
          const stop = (): void => void reader.cancel(attempt.signal.reason).catch(() => undefined);
          attempt.signal.addEventListener('abort', stop, { once: true });
          let size = 0;
          try {
            for (;;) {
              attempt.reset(idle);
              const { value, done } = await abortable(reader.read(), attempt.signal);
              if (done) break;
              size += value.length;
              if (limit !== null && size > limit) {
                void reader.cancel().catch(() => undefined);
                throw tooLarge(status);
              }
              await sink.write(value);
            }
          } finally {
            attempt.signal.removeEventListener('abort', stop);
          }
        } else {
          await response.body?.cancel().catch(() => undefined);
        }
      } catch (error) {
        attempt.done();
        if (error instanceof ProtocolError) throw error; // too large: retrying would not help
        if (signal?.aborted) throw signal.reason ?? error;
        if (ctx.closeSignal?.aborted) throw new APIConnectionError(`${what} was cancelled because the client was closed`, { cause: error });
        if (overdue) throw expired(error);
        const timedOut = attempt.timedOut();
        const phase = timedOut ? 'no_response' : failurePhase(error);
        const name = (error as { name?: string } | null)?.name ?? 'Error';
        logger.debug(`GET ${shown} failed: ${timedOut ? 'timeout' : name} (attempt ${retriesDone + 1})`);
        const decision = policy.decideTransport('GET', phase, { retriesDone });
        if (decision.retry && (await retry(decision.delay, name))) continue;
        // Only the error's name: a fetch error message may repeat the signed link.
        const message = `${phaseMessage(phase, shown)}: ${timedOut ? `no data for ${idle} ms` : name}`;
        throw timedOut
          ? new APITimeoutError(message, { kind: 'read', mayHaveExecuted: false, cause: error })
          : new APIConnectionError(message, { mayHaveExecuted: false, cause: error });
      }
      attempt.done();
      const elapsed = Math.round((runtime.clock() - started) * 1000);
      logger.debug(`GET ${shown} -> ${status} attempt=${retriesDone + 1} elapsed=${elapsed}ms`);
      if (status >= 200 && status < 300) return await sink.finish();
      if (status === 403) {
        throw new DownloadExpiredError(
          `the download link was refused (HTTP 403); it has probably expired. Get the job again for a fresh link: ${shown}`,
          { url: shown },
        );
      }
      // The storage body is not kept: it can echo details of the signed link.
      const { rule, retryAfter } = classifyResponse(status, response.headers, '', { rules: policy.rules });
      const decision = policy.decideStatus('GET', rule, { retriesDone, retryAfter });
      if (decision.retry && (await retry(decision.delay, `HTTP ${status}`))) continue;
      throw buildStatusError(status, response.headers, '', {
        method: 'GET',
        reasonPhrase: `${what} failed: ${response.statusText || `HTTP ${status}`}`,
        rules: policy.rules,
      });
    }
  } catch (error) {
    await sink.discard();
    throw error;
  } finally {
    clearTimeout(timer);
  }
}

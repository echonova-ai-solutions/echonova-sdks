/**
 * Request parameters. Names are camelCase; the SDK sends each one under the
 * API's own name. Parameters you leave out are not sent, so the API's defaults apply.
 */

import type { HeaderValues } from '../core/http.js';
import type { Uploadable } from '../core/files.js';
import type { AgentCallType, AgentChannel, Language } from './models.js';

/** Per-call overrides accepted by every API method (the last argument). */
export interface RequestOptions {
  /** Cancel the call. A POST cancelled after it was sent may still run. */
  signal?: AbortSignal | undefined;
  /** Milliseconds for one attempt. Defaults to a value per operation. */
  timeout?: number | undefined;
  /** Retries for failures that are safe to retry. */
  maxRetries?: number | undefined;
  /** Total milliseconds for the call, retries and rate-limit waits included. */
  deadline?: number | undefined;
  /** Extra headers for this call. A `null` value removes a header. */
  headers?: HeaderValues | undefined;
}

/**
 * Per-call options for the calls that send an `Idempotency-Key`: `textToSpeech.generate`,
 * `textToSpeech.jobs.create`, `speechToText.transcribe`, `speechToText.jobs.create`,
 * `soundCleaning.clean`, `agents.sessions.start`, `agents.create`, `agents.duplicate`,
 * `tools.createWebhook` and `tools.createOpenApi`.
 */
export interface IdempotentRequestOptions extends RequestOptions {
  /**
   * The `Idempotency-Key` to send. By default the SDK makes a new random key for
   * each call and sends it on every retry of that call. Pass your own to send the
   * same request again later, from any process: within 24 hours the API answers
   * with the first result and doesn't charge twice. For `agents.sessions.start` it
   * answers with the same session and token, within 10 minutes.
   */
  idempotencyKey?: string | undefined;
  /**
   * Milliseconds the SDK waits while the first request with this key is still running:
   * it sends it again every 5 s, then throws `RequestInProgressError`. Within any
   * `deadline`. Default 20 minutes.
   */
  waitTimeout?: number | undefined;
}

/**
 * Per-call options for the synchronous calls that make a job: `textToSpeech.generate`,
 * `speechToText.transcribe` and `soundCleaning.clean`.
 */
export interface SyncRequestOptions extends IdempotentRequestOptions {
  /**
   * Milliseconds the SDK waits for a call that is still running: when the first request
   * with this key is still running (it sends it again every 5 s, then throws
   * `RequestInProgressError`), or when the job is still processing after 220 s (the API
   * answers `202`; the SDK polls the job, then throws `JobWaitTimeoutError` with its
   * `jobId`). One budget per call, from the first such answer, within any `deadline`.
   * Default 20 minutes, as for `jobs.wait()`.
   */
  waitTimeout?: number | undefined;
}

// --- Text to Speech -------------------------------------------------------------------------

export interface SpeechParams {
  text: string;
  voiceId: string;
  speed?: number | undefined;
  cfg?: number | undefined;
  /** 16, 32, 48, 64 or 128. */
  numSteps?: number | undefined;
  tashkeel?: boolean | undefined;
  normalize?: boolean | undefined;
  /** 0 to 3, default 0: how strongly the emotions tagged in the text are performed. */
  expressiveness?: number | undefined;
}

export interface ListParams {
  /** How many jobs to skip. Default 0. */
  offset?: number | undefined;
  /** How many jobs per page: 1 to 100, default 20. */
  limit?: number | undefined;
}

// --- Speech to Text -------------------------------------------------------------------------

/**
 * One terminology entry with options, in the API's own field names. A plain
 * string is a keyword with no options. Terms are written exactly as typed.
 */
export interface Keyword {
  term: string;
  variants?: string[];
  blocked?: string[];
  context_words?: string[];
  needs_context?: boolean;
}

/** Terms the transcript should spell your way. Send the full list with every request. */
export interface Terminology {
  keywords: Array<string | Keyword>;
}

export interface TranscribeParams {
  /** The audio: a file path (Node.js, Bun, Deno), a `Blob`/`File`, bytes, a byte stream, or `toFile(...)`. */
  file: Uploadable;
  /**
   * `auto` (the API's default when left out) detects Arabic or English; `ar` for
   * Arabic and mixed Arabic/English; `en` only for wholly English speech.
   */
  language?: Language | undefined;
  numbersAsDigits?: boolean | undefined;
  identifySpeakers?: boolean | undefined;
  /** Your terms. The SDK sends them as the JSON string the API expects; a string is sent as is. */
  terminology?: Terminology | string | undefined;
}

export type ExportFormat = 'txt' | 'srt' | 'json';

export interface ExportParams<F extends ExportFormat = ExportFormat> {
  format: F;
  /** Language of the speaker labels: `en` (default) or `ar`. */
  lang?: 'en' | 'ar' | (string & {}) | undefined;
}

// --- Sound Cleaning -------------------------------------------------------------------------

export interface CleanParams {
  /** The audio: a file path (Node.js, Bun, Deno), a `Blob`/`File`, bytes, a byte stream, or `toFile(...)`. */
  file: Uploadable;
  cutoffFreq?: number | undefined;
  qFactor?: number | undefined;
  targetLufs?: number | undefined;
  truePeakDbfs?: number | undefined;
  compThreshDb?: number | undefined;
  compRatio?: number | undefined;
  compAttackMs?: number | undefined;
  compReleaseMs?: number | undefined;
  /** 16000, 24000, 32000 or 48000. */
  sampleRate?: number | undefined;
  /** 16 or 24. */
  bitDepth?: number | undefined;
}

// --- Widgets and agents ---------------------------------------------------------------------

/** The visitor a widget ticket is for. */
export interface WidgetUser {
  id?: string | undefined;
  name?: string | undefined;
}

export interface CreateTicketParams {
  user?: WidgetUser | undefined;
  channel?: AgentChannel | undefined;
  ttlSeconds?: number | undefined;
  /** For the session the ticket starts, as in `agents.sessions.start()`. */
  variables?: AgentVariables | undefined;
  /** How the agent opens the session the ticket starts. */
  firstMessage?: FirstMessage | undefined;
}

/**
 * Values for the agent's `{{ variables }}`, up to 50 and 2 KB. A name that starts with
 * `secret__` reaches tool headers only, never the model.
 */
export type AgentVariables = Readonly<Record<string, string | number | boolean>>;

/**
 * How the agent opens a session: `text` says your line, with `{{ variables }}` filled in;
 * `preset` uses one of the agent's saved openings; `none` waits for the caller to speak first.
 */
export type FirstMessage = { type: 'text'; text: string } | { type: 'preset'; key: string } | { type: 'none' };

/** One argument of a `ClientTool`, in the API's own field names. */
export interface ClientToolParameter {
  name: string;
  type: 'string' | 'number' | 'boolean' | 'enum';
  description?: string;
  required?: boolean;
  /** The allowed values, for type `enum`. */
  enum_values?: readonly string[];
  /** A fixed value the model never chooses; may use `{{ variable }}`. The app receives it with the other arguments, so don't put anything private in it. */
  value?: string;
}

/** A tool the app that joins the session runs when the agent calls it, in the API's own field names. */
export interface ClientTool {
  name: string;
  /** Tells the model when to use the tool. */
  description: string;
  parameters?: readonly ClientToolParameter[];
  /** `false`: the agent goes on without waiting for an answer. Default `true`. */
  expects_response?: boolean;
  /** How long the agent waits for an answer, 1 to 60. Default 10. */
  timeout_seconds?: number;
}

/** Everything you leave out keeps the agent's own setting. */
export interface StartSessionParams {
  /** `voice` for a room you speak in, `chat` for a text session. */
  channel?: AgentChannel | undefined;
  /** Such as `ar`; one of the agent's voices must speak it. */
  language?: string | undefined;
  variables?: AgentVariables | undefined;
  firstMessage?: FirstMessage | undefined;
  /** 30 to 600: the caller's silence before the agent ends the call. Voice only. */
  idleTimeoutSeconds?: number | undefined;
  /** 0 to 600: the longest pause; 0 turns pausing off. Voice only. */
  maxPauseSeconds?: number | undefined;
  /** Tools the joining app runs, on top of the agent's saved ones. */
  clientTools?: readonly ClientTool[] | undefined;
  /** `avatar` for a video call, when the agent and the plan have it. */
  callType?: AgentCallType | undefined;
  /** Run the agent's unpublished workflow, to test it. */
  draftWorkflow?: boolean | undefined;
}

export interface ListSessionsParams {
  /** Only open sessions can be listed. */
  status?: 'active' | undefined;
}

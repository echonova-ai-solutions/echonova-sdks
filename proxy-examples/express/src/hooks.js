// The parts you replace: who the end user is, how much they may use, and which jobs are theirs.
// Pass your own versions to createProxy(settings, { authenticate, quota, jobs }).

import { timingSafeEqual } from 'node:crypto';

/**
 * Returns your user's id, or null to reject the request with 401.
 * Called for REST requests (an Express request) and for WebSocket upgrades (a plain Node
 * IncomingMessage): use only what both have, such as req.headers.
 * Stream tokens (?access_token= on WebSocket URLs) are checked by the proxy instead of this hook.
 * @typedef {(req: import('node:http').IncomingMessage) => Promise<string | null>} Authenticate
 */

/**
 * Is this user still allowed to stream? false refuses the stream (401) or closes it (1008).
 * Called when a stream opens with a stream token (the upgrade then carries no credentials of
 * its own), and on every open stream once per stream token lifetime (60 s by default), so a user
 * you sign out or block loses stream access within a minute. Return false for a user whose
 * sessions have all ended or who is blocked.
 * @typedef {(userId: string) => Promise<boolean>} IsActive
 */

/**
 * DEMO ONLY - REPLACE THIS when your users can be signed out or blocked: every user stays active.
 * @type {IsActive}
 */
export const alwaysActive = async () => true;

/**
 * @typedef {object} Quota
 * @property {(userId: string) => Promise<number | null>} allowRequest
 *   null to allow the request, or the number of seconds to wait (sent as Retry-After).
 * @property {(userId: string) => Promise<boolean>} acquireStream
 *   Reserve a concurrent-stream slot. false rejects the stream with 429.
 * @property {(userId: string) => Promise<void>} releaseStream
 *   Give back a slot reserved by acquireStream (always called once the stream ends).
 */

/**
 * Which of your users owns which job.
 *
 * Every user's calls reach EchoNova with the same workspace key, so the API can't tell your users'
 * jobs apart. The proxy records the job each successful create (and each Speech to Text stream)
 * returns as the calling user's, and answers 404 when another user reads, exports or deletes it.
 * Keep these records in your database, next to the rest of your user's data.
 *
 * A delete is two calls, so that the owner check and the delete are one step: beginDelete decides
 * and marks the job, the proxy deletes it at EchoNova, endDelete settles it. While the mark is
 * set, record refuses the job: the API can hand the same job to another user for the same input
 * while it is being deleted, and that user must not be given a job that is about to disappear.
 * In a database, make beginDelete one transaction (or one conditional update).
 * @typedef {object} JobOwners
 * @property {(product: string, jobId: string, userId: string) => Promise<boolean | void>} record
 *   Remember that userId created the job. product is 'text-to-speech', 'speech-to-text',
 *   'sound-cleaning' or 'agent-sessions'. Return false, and record nothing, while the job is being
 *   deleted (see beginDelete): the proxy then answers 503 and the app retries.
 * @property {(product: string, jobId: string, userId: string) => Promise<boolean>} isOwner
 *   Did userId create the job? false makes the proxy answer 404.
 * @property {(product: string, jobId: string, userId: string) => Promise<boolean>} beginDelete
 *   userId deletes the job; in one step: if anyone else owns it too, stop counting userId as an
 *   owner and return false (the job stays at EchoNova for the others, and the proxy answers the
 *   delete itself). Otherwise mark the job as being deleted and return true: the proxy deletes it
 *   at EchoNova, then calls endDelete.
 * @property {(product: string, jobId: string, userId: string, deleted: boolean) => Promise<void>} endDelete
 *   The delete that beginDelete started is over. deleted: forget the job. Otherwise (the API
 *   refused, or couldn't be reached) clear the mark: userId still owns it. Always called once.
 */

/**
 * Parse a Cookie header.
 * @param {string | undefined} header
 * @returns {Map<string, string>}
 */
export function parseCookies(header) {
  const cookies = new Map();
  for (const pair of (header ?? '').split(';')) {
    const at = pair.indexOf('=');
    if (at < 0) continue;
    const name = pair.slice(0, at).trim();
    let value = pair.slice(at + 1).trim();
    if (value.startsWith('"') && value.endsWith('"')) value = value.slice(1, -1);
    if (name && !cookies.has(name)) {
      try {
        cookies.set(name, decodeURIComponent(value));
      } catch {
        cookies.set(name, value);
      }
    }
  }
  return cookies;
}

/**
 * DEMO ONLY - REPLACE THIS with your own authentication.
 *
 * Accepts one static token (PROXY_DEMO_TOKEN), sent either as `Authorization: Bearer <token>`
 * or as the session cookie, and treats everyone who has it as the same user. In a real app,
 * verify your own session cookie or access token here (look the session up, or check the
 * JWT's signature, expiry and audience) and return that user's id.
 *
 * @param {string} token
 * @param {string} [cookieName]
 * @returns {Authenticate}
 */
export function demoAuthenticate(token, cookieName = 'session') {
  const expected = Buffer.from(token, 'utf8');
  return async (req) => {
    const [scheme = '', ...rest] = (req.headers.authorization ?? '').split(' ');
    const candidate =
      scheme.toLowerCase() === 'bearer'
        ? rest.join(' ').trim()
        : (parseCookies(req.headers.cookie).get(cookieName) ?? '');
    const given = Buffer.from(candidate, 'utf8');
    if (candidate && given.length === expected.length && timingSafeEqual(given, expected)) return 'demo-user';
    return null;
  };
}

/**
 * Example quota: N requests a minute per user, and a cap on concurrent streams.
 *
 * Every REST request and every stream connection counts as a request. The concurrent-stream
 * caps apply per user and across all users. The EchoNova workspace limits each kind on its own
 * (concurrentTtsStreams and concurrentSttStreams, 10 each when the plan sets none); the default
 * total of 10 counts both kinds together, so this proxy alone never goes over either.
 *
 * State lives in this process. With several proxy instances, keep these counters in a shared
 * store (Redis or your database) instead.
 *
 * @implements {Quota}
 */
export class InMemoryQuota {
  /**
   * @param {{ requestsPerMinute?: number, maxStreamsPerUser?: number, maxStreamsTotal?: number, clock?: () => number }} [options]
   *   clock returns milliseconds (monotonic).
   */
  constructor({
    requestsPerMinute = 60,
    maxStreamsPerUser = 2,
    maxStreamsTotal = 10,
    clock = () => performance.now(),
  } = {}) {
    this.requestsPerMinute = requestsPerMinute;
    this.maxStreamsPerUser = maxStreamsPerUser;
    this.maxStreamsTotal = maxStreamsTotal;
    this.clock = clock;
    /** @type {Map<string, number[]>} */
    this.requests = new Map();
    /** @type {Map<string, number>} */
    this.streams = new Map();
    this.totalStreams = 0;
  }

  /** @param {string} userId */
  async allowRequest(userId) {
    const now = this.clock();
    const window = (this.requests.get(userId) ?? []).filter((t) => t > now - 60_000);
    this.requests.set(userId, window);
    if (window.length >= this.requestsPerMinute) {
      return Math.max(1, Math.ceil((window[0] + 60_000 - now) / 1000));
    }
    window.push(now);
    this.forgetIdle(now);
    return null;
  }

  /** @param {string} userId */
  async acquireStream(userId) {
    const mine = this.streams.get(userId) ?? 0;
    if (mine >= this.maxStreamsPerUser || this.totalStreams >= this.maxStreamsTotal) return false;
    this.streams.set(userId, mine + 1);
    this.totalStreams += 1;
    return true;
  }

  /** @param {string} userId */
  async releaseStream(userId) {
    const mine = this.streams.get(userId) ?? 0;
    if (mine <= 0) return;
    this.totalStreams -= 1;
    if (mine > 1) this.streams.set(userId, mine - 1);
    else this.streams.delete(userId);
  }

  /** Keep memory bounded: drop users with no request in the last minute. @param {number} now */
  forgetIdle(now) {
    if (this.requests.size <= 10_000) return;
    for (const [user, window] of this.requests) {
      if (!window.length || window[window.length - 1] <= now - 60_000) this.requests.delete(user);
    }
  }
}

/**
 * DEMO ONLY - REPLACE THIS with a table in your database.
 *
 * Keeps job owners in this process, for the most recent maxJobs jobs. A job that falls out (or
 * that was created before a restart, or on another instance) is 404 for everyone, its owner too:
 * the store fails closed. Store (product, jobId, userId) rows in your database instead, and list a
 * user's jobs from there.
 *
 * A job can have more than one owner: the API returns the same job for the same synthesis input
 * within 24 hours, so two users who send the same text both get it.
 *
 * @implements {JobOwners}
 */
export class InMemoryJobOwners {
  /** @param {{ maxJobs?: number }} [options] */
  constructor({ maxJobs = 100_000 } = {}) {
    this.maxJobs = maxJobs;
    /** @type {Map<string, Set<string>>} oldest first */
    this.owners = new Map();
    /** @type {Set<string>} jobs whose delete is at EchoNova */
    this.deleting = new Set();
  }

  /** @param {string} product @param {string} jobId @param {string} userId */
  async record(product, jobId, userId) {
    const key = `${product}/${jobId}`;
    if (this.deleting.has(key)) return false;
    const owners = this.owners.get(key) ?? new Set();
    owners.add(userId);
    this.owners.delete(key); // move to the newest end
    this.owners.set(key, owners);
    for (const oldest of this.owners.keys()) {
      if (this.owners.size <= this.maxJobs) break;
      this.owners.delete(oldest);
    }
  }

  /** @param {string} product @param {string} jobId @param {string} userId */
  async isOwner(product, jobId, userId) {
    return this.owners.get(`${product}/${jobId}`)?.has(userId) ?? false;
  }

  // No await in these two: each runs in one step, so no record() can come in between.
  /** @param {string} product @param {string} jobId @param {string} userId */
  async beginDelete(product, jobId, userId) {
    const key = `${product}/${jobId}`;
    const owners = this.owners.get(key);
    if (owners && [...owners].some((owner) => owner !== userId)) {
      owners.delete(userId);
      return false;
    }
    this.deleting.add(key);
    return true;
  }

  /** @param {string} product @param {string} jobId @param {string} _userId @param {boolean} deleted */
  async endDelete(product, jobId, _userId, deleted) {
    const key = `${product}/${jobId}`;
    this.deleting.delete(key);
    if (deleted) this.owners.delete(key);
  }
}

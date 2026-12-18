/**
 * Agent conversations (the history of sessions on every channel) and test runs. Both are
 * read-only and need `agents:read`.
 */

import { UsageError } from '../errors.js';
import { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { PagePromise } from '../core/pagination.js';
import type { Conversation, ConversationDetail, Message, RecordingLink, TestRun, TestRunDetail } from '../types/agent-models.js';
import type { ListConversationsParams, ListTestRunsParams, TranscriptParams } from '../types/agent-params.js';
import type { RequestOptions } from '../types/params.js';
import { APIResource, listOf, model, type AgentRef } from './resource.js';

const parseConversation = model<Conversation>('Conversation', ['id']);
const parseDetail = model<ConversationDetail>('ConversationDetail', ['id']);
const parseMessage = model<Message>('Message', ['id']);
const parseRecording = model<RecordingLink>('RecordingLink', ['url']);
const parseTestRun = model<TestRun>('TestRun', ['id']);
const parseTestRunDetail = model<TestRunDetail>('TestRunDetail', ['id']);

/** `console.log(link)` in Node shows the url as `[secret]`; JSON keeps it. */
function hideUrl(link: RecordingLink): RecordingLink {
  Object.defineProperty(link, Symbol.for('nodejs.util.inspect.custom'), {
    value: () => ({ ...link, url: '[secret]' }),
  });
  return link;
}

function beforeText(before: TranscriptParams['before']): string | undefined {
  if (before instanceof Date) {
    if (Number.isNaN(before.getTime())) throw new UsageError('before must be a valid Date or an ISO 8601 string');
    return before.toISOString();
  }
  return before ?? undefined;
}

export class AgentConversations extends APIResource {
  /** The agent's conversations on every channel, newest first; `for await` over it continues to the next pages. Needs `agents:read`. */
  list(agentId: AgentRef, params: ListConversationsParams = {}, options?: RequestOptions): PagePromise<Conversation> {
    const { offset, limit } = params;
    return this._list(OPS.agentConversationsList, parseConversation, { offset, limit }, options, {}, { agentId });
  }

  /**
   * A conversation with its numbers, variables, tags and workflow path. Needs `agents:read`.
   *
   * `sessionId` is the ID of the session that made it.
   */
  get(agentId: AgentRef, sessionId: string, options?: RequestOptions): APIPromise<ConversationDetail> {
    return this._request(OPS.agentConversationsGet, { path: { agentId, sessionId }, parse: parseDetail }, options);
  }

  /**
   * The conversation's newest `limit` messages, oldest first within the list. Needs `agents:read`.
   *
   * `before` is an ISO 8601 date-time, as text or a `Date`: only messages sent before it come
   * back. To read the page before the one you have, pass the `createdAt` of its oldest message.
   * Text goes to the API as given; a `Date` goes as `toISOString()` (UTC).
   */
  transcript(agentId: AgentRef, sessionId: string, params: TranscriptParams = {}, options?: RequestOptions): APIPromise<Message[]> {
    const send = async () => {
      const query = { limit: params.limit, before: beforeText(params.before) };
      return this._send(
        OPS.agentConversationsTranscript,
        { path: { agentId, sessionId }, query, parse: listOf('Message', parseMessage) },
        options,
      );
    };
    return new APIPromise(send());
  }

  /**
   * A signed link to the call recording, valid 15 minutes. Needs `agents:read`.
   *
   * The link is a credential: `console.log` shows it as `[secret]`. Ask again when it expires.
   */
  recording(agentId: AgentRef, sessionId: string, options?: RequestOptions): APIPromise<RecordingLink> {
    return this._request(
      OPS.agentConversationsRecording,
      { path: { agentId, sessionId }, parse: (data, meta) => hideUrl(parseRecording(data, meta)) },
      options,
    );
  }
}

export class AgentTestRuns extends APIResource {
  /** The latest `limit` test runs (2 by default, at most 10), newest first, as a list (no paging). Needs `agents:read`. */
  list(agentId: AgentRef, params: ListTestRunsParams = {}, options?: RequestOptions): APIPromise<TestRun[]> {
    return this._request(
      OPS.agentTestRunsList,
      { path: { agentId }, query: { limit: params.limit }, parse: listOf('TestRun', parseTestRun) },
      options,
    );
  }

  /** A test run with its messages, oldest first. Needs `agents:read`. */
  get(agentId: AgentRef, testRunId: string, options?: RequestOptions): APIPromise<TestRunDetail> {
    return this._request(OPS.agentTestRunsGet, { path: { agentId, testRunId }, parse: parseTestRunDetail }, options);
  }
}

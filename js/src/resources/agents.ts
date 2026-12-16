/** Live voice and chat sessions with an agent. Needs the `agents:talk` scope on the key. */

import type { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { ActiveAgentSession, AgentSessionDetail, StartedAgentSession } from '../types/models.js';
import type { IdempotentRequestOptions, ListSessionsParams, RequestOptions, StartSessionParams } from '../types/params.js';
import { MalformedEnvelopeError } from '../core/envelope.js';
import { APIResource, compact, model, type ClientContext } from './resource.js';

const parseDetail = model<AgentSessionDetail>('AgentSession', ['id', 'status']);
const parseActive = model<ActiveAgentSession>('ActiveAgentSession', ['id', 'status']);
const parseStarted = model<StartedAgentSession>('StartedAgentSession', ['id', 'status', 'token']);

/** `console.log(session)` in Node shows the token as `[secret]`; JSON keeps it, to hand to the joining client. */
function hideToken(session: StartedAgentSession): StartedAgentSession {
  Object.defineProperty(session, Symbol.for('nodejs.util.inspect.custom'), {
    value: () => ({ ...session, token: '[secret]' }),
  });
  return session;
}

export class AgentSessions extends APIResource {
  /**
   * Start a voice or chat session and get its room token and address.
   *
   * The token is sent only in this response: hand it to the client that joins
   * and keep it out of logs. Uses workspace credits; the agent's own chat and
   * call limits apply.
   *
   * Every call sends an `Idempotency-Key`, so it is retried safely after a lost
   * response or a server error: the API answers a repeat with the same session
   * and token. Pass your own `idempotencyKey` to repeat a start yourself, within
   * 10 minutes; after that it starts a new session. A busy agent throws
   * `ConcurrencyLimitError` and isn't retried: try again after its `retryAfter`.
   */
  start(agentId: string, params: StartSessionParams = {}, options?: IdempotentRequestOptions): APIPromise<StartedAgentSession> {
    const json = compact({
      channel: params.channel,
      language: params.language,
      variables: params.variables,
      first_message: params.firstMessage,
      idle_timeout_seconds: params.idleTimeoutSeconds,
      max_pause_seconds: params.maxPauseSeconds,
      client_tools: params.clientTools,
      call_type: params.callType,
      draft_workflow: params.draftWorkflow,
    });
    return this._idempotent(
      OPS.agentSessionsStart,
      { path: { agentId }, json, parse: (data, meta) => hideToken(parseStarted(data, meta)) },
      options,
    );
  }

  /**
   * The agent's open sessions, newest first: end the ones you no longer use. Only
   * sessions started through the API or the portal; phone calls and website widgets
   * aren't listed.
   */
  list(agentId: string, params: ListSessionsParams = {}, options?: RequestOptions): APIPromise<ActiveAgentSession[]> {
    return this._request(
      OPS.agentSessionsList,
      {
        path: { agentId },
        query: { status: params.status ?? 'active' },
        parse: (data, meta) => {
          if (!Array.isArray(data)) throw new MalformedEnvelopeError('expected a list of sessions');
          return data.map((item) => parseActive(item, meta));
        },
      },
      options,
    );
  }

  /** The session's status, what it started with and why it ended. The token is never returned again. */
  get(agentId: string, sessionId: string, options?: RequestOptions): APIPromise<AgentSessionDetail> {
    return this._request(OPS.agentSessionsGet, { path: { agentId, sessionId }, parse: parseDetail }, options);
  }

  /** End the session and close its room. Ending a session that already ended returns its final status, so it is safe to call again. */
  end(agentId: string, sessionId: string, options?: RequestOptions): APIPromise<AgentSessionDetail> {
    return this._request(OPS.agentSessionsEnd, { path: { agentId, sessionId }, parse: parseDetail }, options);
  }
}

export class Agents extends APIResource {
  readonly sessions: AgentSessions;

  constructor(client: ClientContext) {
    super(client);
    this.sessions = new AgentSessions(client);
  }
}

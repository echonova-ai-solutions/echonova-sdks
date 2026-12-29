# Agents and widgets

Two parts of the API let your own product reach your EchoNova agents:

- **Widget tickets** let one signed-in visitor open a private website widget.
- **Agent sessions** start a live voice or chat session with an agent, which your own app then joins.

Both hand out a secret that opens a session for one person, and starting a session spends your workspace's credits. So both belong on your server, behind your own sign-in.

To create agents and change their knowledge, tools and workflow from code, see [Managing agents](agent-management.md).

## Call them from your server only

- **Never call these from a browser or an app.** The API key must stay on your server (see [Authentication](authentication.md)). Your backend decides which of your users may open a widget or start a session, makes the call, and passes the result to that user's client over your own authenticated connection.
- For voice calls in a Flutter app, the [reference proxies](../../proxy-examples/README.md) can forward agent sessions for the agents you list. They never forward widget tickets.
- **The key needs the right access.** Widget tickets need access to Agents on the key; agent sessions need the "Talk to agents" (`agents:talk`) scope. Without it the API answers with `PermissionDeniedError` (`PermissionDeniedException` in Dart).

## Widget tickets

A private widget opens only with a ticket. `widgets.create_ticket()` (`createTicket()`) mints one for a visitor of your site who is signed in to your product:

- `public_id` is the widget ID from the widget's settings; it starts with `wdg_`. The widget must be private and turned on.
- `user` describes the visitor: `id` is your own ID for them (the widget's per-visitor daily limit counts by it), and `name` is shown in Conversations.
- `channel` restricts the ticket to `voice` or `chat`; leave it out to allow both.
- `variables` and `first_message` (`firstMessage`) apply to the session the ticket starts. They work as in [a session start](#choose-how-the-session-starts).
- `ttl_seconds` (`ttlSeconds`) is how long the ticket stays valid. The allowed range and the default are in the published [OpenAPI spec](https://api.echonova.ai/openapi.json) (`POST /v1/widgets/{publicId}/tickets`).

The result holds the `ticket` and when it expires (`expires_at`, `expiresAt`). A ticket works once and starts one widget session. **Treat it as a secret:** send it only to that visitor's browser, and don't log or store it. Minting is free, so if a call fails or the visitor needs another session, mint a new ticket; one that is never used simply expires.

**Python**

```python
from echonova import EchoNova

client = EchoNova()  # a key with access to Agents
WIDGET_ID = "wdg_a1B2c3D4e5F6g7H8i9J0"  # from the widget's settings


def widget_ticket(user_id: str, user_name: str) -> dict[str, str]:
    """Call this from your own endpoint, for the visitor who is signed in to it."""
    minted = client.widgets.create_ticket(WIDGET_ID, user={"id": user_id, "name": user_name}, ttl_seconds=300)
    expires = minted.expires_at.isoformat() if minted.expires_at else ""
    return {"ticket": minted.ticket, "expiresAt": expires}  # for this visitor's browser only
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova(); // a key with access to Agents
const widgetId = 'wdg_a1B2c3D4e5F6g7H8i9J0'; // from the widget's settings

/** Call this from your own endpoint, for the visitor who is signed in to it. */
async function widgetTicket(userId: string, userName: string): Promise<{ ticket: string; expiresAt: string }> {
  const { ticket, expiresAt } = await client.widgets.createTicket(widgetId, {
    user: { id: userId, name: userName },
    ttlSeconds: 300,
  });
  return { ticket, expiresAt }; // for this visitor's browser only
}
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova(); // a key with access to Agents
const widgetId = 'wdg_a1B2c3D4e5F6g7H8i9J0'; // from the widget's settings

/// Call this from your own endpoint, for the visitor who is signed in to it.
Future<Map<String, String>> widgetTicket(String userId, String userName) async {
  final minted = await client.widgets.createTicket(
    widgetId,
    user: WidgetUser(id: userId, name: userName),
    ttlSeconds: 300,
  );
  return {
    'ticket': minted.ticket, // for this visitor's browser only
    'expiresAt': minted.expiresAt?.toIso8601String() ?? '',
  };
}
```

A widget that doesn't exist (or belongs to another workspace) raises `NotFoundError`; one that is public, which needs no ticket, or turned off raises `InvalidRequestError` with the API's message.

## Agent sessions

A live session is the same session the Test button on an agent runs in the portal. You start it from your server, your user's app joins the room, and you end it when the user is done. How the app joins (the public docs use the `livekit-client` package) is on [Live sessions with an agent](https://echonova.ai/docs/developers/live-sessions).

- `agents.sessions.start(agent_id, channel=...)` starts a `voice` session (the API's default) or a `chat` session. The result has the session `id`, its `status`, the room address `ws_url` (`wsUrl`) and the room `token`. A chat session's first agent message is in `greeting`.
- `agents.sessions.list(agent_id)` returns the agent's open sessions, newest first, so you can end the ones you no longer use. Phone calls and website widgets aren't listed.
- `agents.sessions.get(agent_id, session_id)` returns the status: `active` while it is open, then `ended`, or `failed` or `out_of_credits` when it stopped early. Treat any other value as not active. It also has the `language` and `variables` the session started with (`variables` is empty unless the key also has the `agents:read` scope), and why it ended (`end_reason`, `endReason`).
- `agents.sessions.end(agent_id, session_id)` ends the session and closes its room. Ending a session that already ended returns its final status, so it is safe to call twice. A key without the `agents:write` scope can end only the sessions started by the member who created the key; for another one it gets a `PermissionDeniedError`.

**Python**

```python
from echonova import EchoNova

client = EchoNova()  # a key with the agents:talk scope
agent_id = "..."  # the agent's ID

session = client.agents.sessions.start(agent_id, channel="voice")
# Send these to the one client that joins the room, over your own authenticated connection.
join = {"sessionId": session.id, "wsUrl": session.ws_url, "token": session.token}

status = client.agents.sessions.get(agent_id, session.id).status  # active, ended, failed, out_of_credits
client.agents.sessions.end(agent_id, session.id)  # when the user is done
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova(); // a key with the agents:talk scope
const agentId = '...'; // the agent's ID

const session = await client.agents.sessions.start(agentId, { channel: 'voice' });
// Send these to the one client that joins the room, over your own authenticated connection.
const join = { sessionId: session.id, wsUrl: session.wsUrl, token: session.token };

const { status } = await client.agents.sessions.get(agentId, session.id); // active, ended, failed, out_of_credits
await client.agents.sessions.end(agentId, session.id); // when the user is done
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova(); // a key with the agents:talk scope
const agentId = '...'; // the agent's ID

final session = await client.agents.sessions.start(agentId, channel: AgentChannel.voice);
// Send these to the one client that joins the room, over your own authenticated connection.
final join = {'sessionId': session.id, 'wsUrl': session.wsUrl, 'token': session.token};

final status = (await client.agents.sessions.get(agentId, session.id)).status; // active, ended, ...
await client.agents.sessions.end(agentId, session.id); // when the user is done
client.close();
```

### The room token is a secret

The `token` opens the session's room. The API sends it only in the response to `start()`; `get()` and `end()` never return it.

- Hand it only to the client that joins the room. Don't log it, store it or put it in a URL.
- The SDK keeps it out of its own logs and errors. In Python it is left out of `repr()`, but `to_dict()` and `.raw` include it. In Node.js, `console.log(session)` shows it as `[secret]`, but `JSON.stringify(session)` keeps it. In Dart it is left out of `toString()`.
- A token opens one session. To talk again, start a new session.

### Choose how the session starts

Everything you leave out keeps the agent's own setting.

| Python | TypeScript, Dart | What it does |
| --- | --- | --- |
| `language` | `language` | The call's language, such as `ar`. One of the agent's voices must speak it. |
| `variables` | `variables` | Values for the agent's `{{ variables }}`: up to 50, and 2 KB in all. |
| `first_message` | `firstMessage` | How the agent opens: your own text, one of its saved openings, or nothing, so that the caller speaks first. |
| `idle_timeout_seconds` | `idleTimeoutSeconds` | Silence before the agent ends the call, 30 to 600 seconds. Voice only. |
| `max_pause_seconds` | `maxPauseSeconds` | The longest pause, up to 600 seconds. 0 turns pausing off. Voice only. |
| `client_tools` | `clientTools` | Tools the joining app runs during this call, on top of the agent's saved ones. |
| `call_type` | `callType` | `avatar` for a video call. When the agent or the plan has none, the call starts as voice and `avatar_unavailable` (`avatarUnavailable`) says why. |
| `draft_workflow` | `draftWorkflow` | Runs the agent's unpublished workflow, to test it. The key also needs the `agents:write` scope. Such a session sends no webhooks. |

A variable whose name starts with `secret__` reaches your tools' headers only, never the model, the transcript or the logs. Set those on your server, never in an app.

**Python**

```python
from echonova import EchoNova

client = EchoNova()
agent_id = "..."  # the agent's ID

session = client.agents.sessions.start(
    agent_id,
    language="ar",
    variables={"name": "Sara", "visits": 3},
    first_message={"type": "preset", "key": "returning_customer"},
    max_pause_seconds=300,
    client_tools=[
        {
            "name": "open_cart",
            "description": "Opens the cart screen in the app",
            "parameters": [{"name": "cart_id", "type": "string", "required": True}],
        }
    ],
)
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const agentId = '...'; // the agent's ID

const session = await client.agents.sessions.start(agentId, {
  language: 'ar',
  variables: { name: 'Sara', visits: 3 },
  firstMessage: { type: 'preset', key: 'returning_customer' },
  maxPauseSeconds: 300,
  clientTools: [
    {
      name: 'open_cart',
      description: 'Opens the cart screen in the app',
      parameters: [{ name: 'cart_id', type: 'string', required: true }],
    },
  ],
});
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova();
const agentId = '...'; // the agent's ID

final session = await client.agents.sessions.start(
  agentId,
  language: 'ar',
  variables: {'name': 'Sara', 'visits': 3},
  firstMessage: const FirstMessage.preset('returning_customer'),
  maxPauseSeconds: 300,
  clientTools: const [
    ClientToolSpec(
      'open_cart',
      description: 'Opens the cart screen in the app',
      parameters: [ClientToolParameter('cart_id', required: true)],
    ),
  ],
);
client.close();
```

In a Flutter app, the [`echonova_ai_flutter`](../../flutter/README.md) package joins the call and answers client tools.

### Starting is safe to retry

Every `start()` sends an `Idempotency-Key`, the same one on each retry. The API answers a repeat within 10 minutes with the same session and token, so the SDK retries a lost response or a server error without opening a second session. To repeat a start yourself, pass your own key (`idempotency_key=` in Python, `idempotencyKey` in the options elsewhere) or the one on the error. After 10 minutes the same key starts a new session.

A busy agent raises `ConcurrencyLimitError` at once instead of keeping your user waiting. `retry_after` (`retryAfter`) says when to try again.

**Python**

```python
from echonova import ConcurrencyLimitError, EchoNova

client = EchoNova()
agent_id = "..."  # the agent's ID

try:
    session = client.agents.sessions.start(agent_id, channel="chat")
    print(session.greeting)  # show it before the user types
except ConcurrencyLimitError as e:
    if e.retry_after is None:
        print("The agent reached its limit for today. Try again tomorrow.")
    else:
        print(f"The agent is busy. Try again in {e.retry_after} seconds.")
```

**TypeScript**

```ts
import EchoNova, { ConcurrencyLimitError } from '@echonova/ai';

const client = new EchoNova();
const agentId = '...'; // the agent's ID

try {
  const session = await client.agents.sessions.start(agentId, { channel: 'chat' });
  console.log(session.greeting); // show it before the user types
} catch (err) {
  if (!(err instanceof ConcurrencyLimitError)) throw err;
  console.log(
    err.retryAfter == null
      ? 'The agent reached its limit for today. Try again tomorrow.'
      : `The agent is busy. Try again in ${err.retryAfter} seconds.`,
  );
}
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova();
const agentId = '...'; // the agent's ID

try {
  final session = await client.agents.sessions.start(agentId, channel: AgentChannel.chat);
  print(session.greeting); // show it before the user types
} on ConcurrencyLimitException catch (e) {
  final wait = e.retryAfter;
  print(wait == null
      ? 'The agent reached its limit for today. Try again tomorrow.'
      : 'The agent is busy. Try again in ${wait.inSeconds} seconds.');
}
client.close();
```

### Know when a session ends

Subscribe a webhook to `session.ended` and `session.transcript_ready` instead of polling `get()`. See [Webhooks](webhooks.md). A `draft_workflow` session sends neither, so read it with `get()`.

### Limits and credits

What the API docs say about live sessions (see [Live sessions with an agent](https://echonova.ai/docs/developers/live-sessions) for the current values):

- A session uses workspace credits, as a test in the portal does. They don't count against the key's Credit Limit. A workspace with no credits is refused before the session starts (`InsufficientBalanceError`), and nothing is charged.
- The agent's own call and chat limits, and the plan's limit of calls and chats open at once, apply. Each raises `ConcurrencyLimitError` and isn't retried. When the agent or the workspace already has as many calls or chats open as it allows, `retry_after` (`retryAfter`) is 30 seconds. When the agent reached its limit for today, it is `None` (`null`): try again after midnight UTC.
- Starts are rate-limited per key. The SDK waits and retries when the API says how long to wait, then raises `RateLimitError`.
- An archived agent can't start sessions: restore it first.

## See also

- [Managing agents](agent-management.md): create agents, and manage their knowledge, tools, workflow and conversations.
- [Live sessions with an agent](https://echonova.ai/docs/developers/live-sessions): joining a voice or chat room from your app.
- API reference: [start](https://echonova.ai/docs/reference/agents-start-session), [list](https://echonova.ai/docs/reference/agents-list-sessions), [get](https://echonova.ai/docs/reference/agents-get-session) and [end](https://echonova.ai/docs/reference/agents-end-session) a session.
- [Errors](errors.md): what each error means and what to do.

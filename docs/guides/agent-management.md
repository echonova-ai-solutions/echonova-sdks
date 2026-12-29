# Managing agents

The Python, TypeScript and Dart SDKs can build and run EchoNova agents from code: create an agent, give it knowledge and tools, edit its workflow, and read its conversations. Starting a live session with an agent is in [Agents and widgets](agents-and-widgets.md).

- **Call these from your server only.** They need an API key, and the key must stay on your server (see [Authentication](authentication.md)). The Flutter package has none of them: Flutter apps only join calls.
- **Python names are shown in the text.** TypeScript and Dart use the same names in camelCase (`agents.client_tools` is `agents.clientTools`).
- **Every method that takes an agent ID also takes an agent object**, such as the result of `agents.create()` or an item of `agents.list()`. In Python and TypeScript that is any object with an `id`; in Dart it is an `Agent` or an `AgentSummary`.

## Access scopes

The key needs these scopes. Without them the API answers with `PermissionDeniedError` (`PermissionDeniedException` in Dart). The SDK doesn't check them; the server decides.

| Calls | Scope on the key |
| --- | --- |
| Reading agents, their conversations, test runs, knowledge, tools, workflow, client tools, greeting presets, variable usage and widget; `agent_voices` and `llm` | `agents:read` |
| Creating, changing, copying, archiving and restoring agents, and every other change under `agents` (sessions excepted) | `agents:write` |
| Starting and ending sessions (`agents.sessions`, see [Agents and widgets](agents-and-widgets.md)) | `agents:talk` |
| Every `tools`, `secrets` and `auth_connections` call, reads included | `tools:write` |
| `agents.tools.attach`, `detach` and `set_assignments`; every change to `agents.client_tools`; linking databases in `agents.update` (`db_tools` `enabled` or `resource_ids`) | `agents:write`, and the key's creator also needs the Manage tools permission in the workspace |

The member who created the key also needs the matching permission in the workspace: view agents for reads, manage agents for changes, and manage tools for every `tools`, `secrets` and `auth_connections` call. If one is missing, the API answers 403 "The member who created this API key cannot view agents." (or "manage agents", "manage tools").

## Retries

- `agents.create`, `agents.duplicate`, `tools.create_webhook` and `tools.create_openapi` send an `Idempotency-Key` on every call, so a lost response is retried without making a second agent or tool. Pass your own `idempotency_key` (`idempotencyKey` in the request options) to repeat a create yourself. See [Errors](errors.md#idempotency-keys).
- Other changes (`POST`, `PUT` and `PATCH` without a key, such as `agents.update`) are not sent again after a lost response, because the change may have been made. Their error has `may_have_executed` (`mayHaveExecuted`) set: read the agent back before you send the change again.

## Create an agent

An agent needs a name, instructions (`system_prompt`), at least one voice and a language model. Read the voices from `agent_voices.list()` and the models from `llm.models()` (see [Voices and models](#voices-and-models)).

- `agents.create()` returns the new agent. `variables` declares the `{{ variables }}` the instructions and the first message use.
- `agents.update(agent_id, ...)` sends only the fields you pass; the rest keep their value. `variables` and `voices` replace the whole list.
- `agents.list()` lists agents, last changed first, without the archived ones; `status="archived"` lists those, and `q` matches part of the name. Iterating the page continues through the next pages; in Dart, `list()` returns one page and `listAll()` pages through them all.
- `agents.get()` returns all the settings. `agents.compare()` takes 2 to 4 agents, with their numbers for the last 30 days.
- `agents.duplicate()` copies an agent. `agents.archive()` stops it answering on every channel, and nothing is deleted; `agents.restore()` brings it back.
- `agents.widget.get()` returns the agent's website widget settings, or `None` (`null`) when it has no widget.

**Python**

```python
from echonova import EchoNova

client = EchoNova()  # a key with agents:read and agents:write

agent = client.agents.create(
    name="Order help",
    system_prompt="You help callers with their orders. Keep answers short.",
    voices=[{"voice_id": "...", "language": "ar"}],  # an id from agent_voices.list()
    llm_model="...",  # a model from llm.models()
    first_message="Hello {{ customer_name }}, how can I help?",
    variables=[
        {"name": "customer_name", "kind": "input", "type": "string"},
        {"name": "order_status", "kind": "state", "type": "string"},
    ],
)
print(agent.id)

agent = client.agents.update(agent, description="Answers questions about orders")
for summary in client.agents.list(q="Order"):
    print(summary.id, summary.name, summary.status)
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova(); // a key with agents:read and agents:write

let agent = await client.agents.create({
  name: 'Order help',
  systemPrompt: 'You help callers with their orders. Keep answers short.',
  voices: [{ voiceId: '...', language: 'ar' }], // an id from agentVoices.list()
  llmModel: '...', // a model from llm.models()
  firstMessage: 'Hello {{ customer_name }}, how can I help?',
  variables: [
    { name: 'customer_name', kind: 'input', type: 'string' },
    { name: 'order_status', kind: 'state', type: 'string' },
  ],
});
console.log(agent.id);

agent = await client.agents.update(agent, { description: 'Answers questions about orders' });
for await (const summary of client.agents.list({ q: 'Order' })) {
  console.log(summary.id, summary.name, summary.status);
}
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova(); // a key with agents:read and agents:write

var agent = await client.agents.create(const CreateAgentParams(
  name: 'Order help',
  systemPrompt: 'You help callers with their orders. Keep answers short.',
  voices: [
    {'voiceId': '...', 'language': 'ar'}, // an id from agentVoices.list
  ],
  llmModel: '...', // a model from llm.models
  firstMessage: 'Hello {{ customer_name }}, how can I help?',
  variables: [
    {'name': 'customer_name', 'kind': 'input', 'type': 'string'},
    {'name': 'order_status', 'kind': 'state', 'type': 'string'},
  ],
));
print(agent.id);

agent = await client.agents.update(
  agent,
  const UpdateAgentParams(description: 'Answers questions about orders'),
);
await for (final summary in client.agents.listAll(q: 'Order')) {
  print('${summary.id} ${summary.name} ${summary.status}');
}
client.close();
```

## Knowledge

Knowledge is what the agent answers from. Each source is added to the workspace knowledge and to the agent, and indexed in the background.

- `agents.knowledge.add_text()` adds a text source. `add_web()` adds a public https page; with `type="website"` it follows links from it, `depth` links deep and up to `max_urls` pages. A web source is never re-crawled on a schedule.
- `agents.knowledge.list()` returns the agent's folders and sources, each with its indexing `status`.
- `agents.knowledge.set_rag()` turns answering from knowledge on or off. `top_k` is how many passages it reads for each answer, and `min_similarity` (0 to 1) how close a passage must be to the question.
- **Indexing uses workspace credits**, and the key's credit limit doesn't cap it.

**Python**

```python
from echonova import EchoNova

client = EchoNova()
agent_id = "agt_..."  # the agent's ID

client.agents.knowledge.add_text(agent_id, name="Delivery times", content="Orders ship within two working days.")
client.agents.knowledge.add_web(agent_id, url="https://example.com/help", type="website", depth=2, max_urls=50)
client.agents.knowledge.set_rag(agent_id, enabled=True, top_k=5)

for item in client.agents.knowledge.list(agent_id):
    print(item.name, item.kind, item.status)
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const agentId = 'agt_...'; // the agent's ID

await client.agents.knowledge.addText(agentId, { name: 'Delivery times', content: 'Orders ship within two working days.' });
await client.agents.knowledge.addWeb(agentId, { url: 'https://example.com/help', type: 'website', depth: 2, maxUrls: 50 });
await client.agents.knowledge.setRag(agentId, { enabled: true, topK: 5 });

for (const item of await client.agents.knowledge.list(agentId)) {
  console.log(item.name, item.kind, item.status);
}
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova();
const agentId = 'agt_...'; // the agent's ID

await client.agents.knowledge.addText(agentId,
    name: 'Delivery times', content: 'Orders ship within two working days.');
await client.agents.knowledge.addWeb(agentId,
    url: 'https://example.com/help', type: 'website', depth: 2, maxUrls: 50);
await client.agents.knowledge.setRag(agentId, enabled: true, topK: 5);

for (final item in await client.agents.knowledge.list(agentId)) {
  print('${item.name} ${item.kind} ${item.status}');
}
client.close();
```

## Tools

Tools let the agent call your APIs during a conversation. You make them once in the workspace, then attach them to agents.

**Workspace tools.** Every call here needs `tools:write`.

- `tools.create_webhook()` makes a tool that calls one public https URL. Each parameter is filled by the model (`value_type` `llm`), fixed (`constant`), or taken from the vault (`secret`, header parameters only).
- `tools.preview_openapi()` lists the operations an OpenAPI document holds, and saves nothing. `tools.create_openapi()` imports the document (`spec` as a dict, or `url`) as one tool; `include_operations` picks operations by name.
- Secrets and credentials are referenced by ID only, from `secrets.list()` and `auth_connections.list()`. Their values are never returned, and they can only be entered in the portal.
- `tools.list()` and `tools.get()` read the workspace tools. The API can't delete tools.

**Attach them to an agent.** `agents.tools.attach()` adds tools by ID; tools already attached stay, and if any ID is unknown nothing is attached. `detach()` removes them from the agent; they stay in the workspace. `set_assignments()` saves fields of a tool's answer into the agent's `state` variables. `agents.tools.list()` returns the built-in tools and the attached ones.

**Python**

```python
from echonova import EchoNova

client = EchoNova()  # a key with tools:write and agents:write
agent_id = "agt_..."

for secret in client.secrets.list():
    print(secret.id, secret.name)  # the value is never returned

tool = client.tools.create_webhook(
    name="order_status",
    description="Looks up the status of an order by its number.",
    webhook={
        "target": {"url": "https://api.example.com/orders/{order_id}", "method": "GET"},
        "parameters": [
            {
                "location": "path",
                "name": "order_id",
                "data_type": "string",
                "required": True,
                "value_type": "llm",
                "description": "The order number the caller gives",
            },
            {
                "location": "header",
                "name": "Authorization",
                "data_type": "string",
                "required": True,
                "value_type": "secret",
                "secret_id": "...",  # an id from secrets.list()
            },
        ],
    },
)

preview = client.tools.preview_openapi(url="https://api.example.com/openapi.json")
for operation in preview.operations or ():
    print(operation.name, operation.method, operation.path)

client.agents.tools.attach(agent_id, [tool.id])
client.agents.tools.set_assignments(agent_id, tool.id, [{"path": "status", "variable": "order_status"}])
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova(); // a key with tools:write and agents:write
const agentId = 'agt_...';

for await (const secret of client.secrets.list()) {
  console.log(secret.id, secret.name); // the value is never returned
}

const tool = await client.tools.createWebhook({
  name: 'order_status',
  description: 'Looks up the status of an order by its number.',
  webhook: {
    target: { url: 'https://api.example.com/orders/{order_id}', method: 'GET' },
    parameters: [
      {
        location: 'path',
        name: 'order_id',
        dataType: 'string',
        required: true,
        valueType: 'llm',
        description: 'The order number the caller gives',
      },
      {
        location: 'header',
        name: 'Authorization',
        dataType: 'string',
        required: true,
        valueType: 'secret',
        secretId: '...', // an id from secrets.list()
      },
    ],
  },
});

const preview = await client.tools.previewOpenApi({ url: 'https://api.example.com/openapi.json' });
for (const operation of preview.operations) console.log(operation.name, operation.method, operation.path);

await client.agents.tools.attach(agentId, [tool.id]);
await client.agents.tools.setAssignments(agentId, tool.id, [{ path: 'status', variable: 'order_status' }]);
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova(); // a key with tools:write and agents:write
const agentId = 'agt_...';

await for (final secret in client.secrets.listAll()) {
  print('${secret.id} ${secret.name}'); // the value is never returned
}

final tool = await client.tools.createWebhook(
  name: 'order_status',
  description: 'Looks up the status of an order by its number.',
  webhook: {
    'target': {
      'url': 'https://api.example.com/orders/{order_id}',
      'method': 'GET',
    },
    'parameters': [
      {
        'location': 'path',
        'name': 'order_id',
        'dataType': 'string',
        'required': true,
        'valueType': 'llm',
        'description': 'The order number the caller gives',
      },
      {
        'location': 'header',
        'name': 'Authorization',
        'dataType': 'string',
        'required': true,
        'valueType': 'secret',
        'secretId': '...', // an id from secrets.list
      },
    ],
  },
);

final preview = await client.tools
    .previewOpenApi(url: 'https://api.example.com/openapi.json');
for (final operation in preview.operations ?? const <OpenApiPreviewOperation>[]) {
  print('${operation.name} ${operation.method} ${operation.path}');
}

await client.agents.tools.attach(agentId, [tool.id]);
await client.agents.tools.setAssignments(agentId, tool.id, [
  {'path': 'status', 'variable': 'order_status'},
]);
client.close();
```

## Workflow

A workflow has a draft and a published version. Calls run the published version, so changing the draft changes nothing until you publish it.

- `agents.workflow.get()` returns the draft as a plain dict (`document`, an object in TypeScript, a map in Dart) and its `revision`. An agent with no workflow has `document` `None` and `revision` 0. If the stored draft isn't valid JSON, `document` is empty and the text stays in `raw`.
- `save_draft(agent_id, document, revision=...)` replaces the draft. Pass the `revision` you read. The SDK sends the document as JSON text, as written; a value JSON can't hold raises `UsageError` and nothing is sent.
- To try the draft before you publish it, start a session with `agents.sessions.start(agent_id, draft_workflow=True)` (`draftWorkflow`): that session runs the draft.
- `publish(agent_id, revision=...)` checks the draft and makes it the version new calls run; calls already running keep theirs. A finding with level `error` gives `published` false and changes nothing: the `findings` say what to fix.
- `discard()` sets the draft back to the published version; with nothing published, the workflow is removed. `remove()` removes the draft, the published version and their history.
- **The conflict error.** If someone saved the workflow after you read it, `save_draft()` and `publish()` raise `ConflictError` (Dart `ConflictException`): "The workflow was changed elsewhere, reload and try again". Nothing is saved. It is never retried, and an `except InvalidRequestError` still catches it. Read the workflow again, apply your change to the new revision and save again.

**The document.** `workflow.nodes` holds the steps and `workflow.edges` the connections between them, each keyed by its own ID; `dynamic_variables` holds the workflow's variables. The steps and the conditions a connection can have are described on [Workflows](https://echonova.ai/docs/agents/workflows): a start step, agent steps, saying a line, tool calls, client tools, setting variables and ending the call.

- The empty document in the API reference (`{"workflow": {"nodes": {}, "edges": {}}, "dynamic_variables": {}}`) can be saved but not published: `publish()` answers `published` false with an `error` finding, "A workflow needs exactly one start step".
- The examples below save and publish the smallest workflow that publishes: a start step with one connection, taken every time, to an agent step that adds to the agent's instructions.
- The API reference doesn't list the JSON of each kind of step and condition. To build a larger workflow, make it in the dashboard's workflow editor and read it with `workflow.get()`: the document comes back in the same form, ready to change and save.

**Python**

```python
from echonova import ConflictError, EchoNova

client = EchoNova()
agent_id = "agt_..."

# A start step and one agent step, joined by a connection taken every time.
document = {
    "workflow": {
        "nodes": {
            "start": {"type": "start", "edge_order": ["start_to_greet"]},
            "greet": {
                "type": "override_agent",
                "label": "Greet",
                "prompt_mode": "append",
                "additional_prompt": "Greet the caller and ask how you can help.",
                "tools": {"inherit": True},
                "edge_order": [],
            },
        },
        "edges": {
            "start_to_greet": {"source": "start", "target": "greet", "forward_condition": {"type": "unconditional"}},
        },
    },
    "dynamic_variables": {},
}

# Read it first for its revision. To change the saved draft instead, edit workflow.document.
workflow = client.agents.workflow.get(agent_id)

try:
    draft = client.agents.workflow.save_draft(agent_id, document, revision=workflow.revision or 0)
    result = client.agents.workflow.publish(agent_id, revision=draft.revision or 0)
except ConflictError:
    print("The workflow changed after you read it: read it again and reapply your change.")
else:
    if result.published:
        print("published version", result.version)
    for finding in result.findings or ():
        print(finding.level, finding.code, finding.message)
```

**TypeScript**

```ts
import EchoNova, { ConflictError } from '@echonova/ai';

const client = new EchoNova();
const agentId = 'agt_...';

// A start step and one agent step, joined by a connection taken every time.
const document = {
  workflow: {
    nodes: {
      start: { type: 'start', edge_order: ['start_to_greet'] },
      greet: {
        type: 'override_agent',
        label: 'Greet',
        prompt_mode: 'append',
        additional_prompt: 'Greet the caller and ask how you can help.',
        tools: { inherit: true },
        edge_order: [],
      },
    },
    edges: {
      start_to_greet: { source: 'start', target: 'greet', forward_condition: { type: 'unconditional' } },
    },
  },
  dynamic_variables: {},
};

// Read it first for its revision. To change the saved draft instead, edit workflow.document.
const workflow = await client.agents.workflow.get(agentId);

try {
  const draft = await client.agents.workflow.saveDraft(agentId, document, { revision: workflow.revision });
  const result = await client.agents.workflow.publish(agentId, { revision: draft.revision });
  if (result.published) console.log('published version', result.version);
  for (const finding of result.findings) console.log(finding.level, finding.code, finding.message);
} catch (err) {
  if (!(err instanceof ConflictError)) throw err;
  console.log('The workflow changed after you read it: read it again and reapply your change.');
}
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova();
const agentId = 'agt_...';

// A start step and one agent step, joined by a connection taken every time.
final document = <String, Object?>{
  'workflow': {
    'nodes': {
      'start': {
        'type': 'start',
        'edge_order': ['start_to_greet'],
      },
      'greet': {
        'type': 'override_agent',
        'label': 'Greet',
        'prompt_mode': 'append',
        'additional_prompt': 'Greet the caller and ask how you can help.',
        'tools': {'inherit': true},
        'edge_order': <String>[],
      },
    },
    'edges': {
      'start_to_greet': {
        'source': 'start',
        'target': 'greet',
        'forward_condition': {'type': 'unconditional'},
      },
    },
  },
  'dynamic_variables': <String, Object?>{},
};

// Read it first for its revision. To change the saved draft instead, edit
// workflow.document.
final workflow = await client.agents.workflow.get(agentId);

try {
  final draft = await client.agents.workflow
      .saveDraft(agentId, document, revision: workflow.revision ?? 0);
  final result = await client.agents.workflow
      .publish(agentId, revision: draft.revision ?? 0);
  if (result.published ?? false) print('published version ${result.version}');
  for (final finding in result.findings ?? const <WorkflowFinding>[]) {
    print('${finding.level} ${finding.code} ${finding.message}');
  }
} on ConflictException {
  print('The workflow changed after you read it: '
      'read it again and reapply your change.');
}
client.close();
```

## Client tools and greeting presets

**Client tools** are tools your app runs during a call: the agent asks the app that joined the session, and waits for its answer. How the app answers is in the [Flutter package](../../flutter/README.md#client-tools) and on [Live sessions with an agent](https://echonova.ai/docs/developers/live-sessions).

- `agents.client_tools.create()` adds one. `description` tells the model when to use it. With `expects_response` false the agent goes on at once; otherwise it waits `timeout_seconds` for the answer.
- `update(agent_id, name, ...)` changes the fields you pass; `new_name` (`newName`) renames it. `remove(agent_id, name)` removes it; calls already running keep theirs.
- Each of these returns the agent's whole list of client tools, as `list()` does.

**Greeting presets** are saved opening lines, one text per language. A session start can name one by its key.

- `agents.greeting_presets.put(agent_id, key, texts=...)` creates or replaces one. `{{ variables }}` in the texts are filled at the start of the call. `is_default` uses it when a start names no opening; a new default clears the old one.
- In what `list()` and `put()` return, the default preset has `is_default` true. On the others the field can be missing, which reads as `None` (`undefined` in TypeScript, `null` in Dart), so test for true rather than comparing with false.
- Each text's language must be one the agent has a voice in. A text for any other language is refused with `InvalidRequestError` ("the agent has no en voice"). The examples below write Arabic and English, so their agent needs a voice in each.
- `remove(agent_id, key)` removes it. A later start that names it fails with `preset_not_found`.

**Variables.** `agents.variables.usage()` lists each declared variable with the places that use it. `agents.variables.rename(agent_id, name, to=...)` rewrites every `{{ name }}` in the agent's instructions, openings, client tools and workflow draft. Workspace tools are shared, so a rename doesn't change them: `usage()` names the ones that use the variable.

Removing a client tool or a greeting preset is a `DELETE`. If the response is lost and the SDK retries, the second try can raise `NotFoundError` although the first one succeeded: list them to check.

**Python**

```python
from echonova import EchoNova

client = EchoNova()
agent_id = "agt_..."

client.agents.client_tools.create(
    agent_id,
    name="show_product",
    description="Shows a product card in the app when the caller asks about a product.",
    parameters=[{"name": "product_id", "type": "string", "required": True}],
    timeout_seconds=10,
)
tools = client.agents.client_tools.update(agent_id, "show_product", new_name="show_product_card")
print([tool.name for tool in tools])

client.agents.greeting_presets.put(
    agent_id,
    "returning",
    texts={"ar": "أهلا بعودتك يا {{ customer_name }}", "en": "Welcome back, {{ customer_name }}"},
    is_default=True,
)
for usage in client.agents.variables.usage(agent_id):
    print(usage.name, usage.used_in)
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const agentId = 'agt_...';

await client.agents.clientTools.create(agentId, {
  name: 'show_product',
  description: 'Shows a product card in the app when the caller asks about a product.',
  parameters: [{ name: 'product_id', type: 'string', required: true }],
  timeoutSeconds: 10,
});
const tools = await client.agents.clientTools.update(agentId, 'show_product', { newName: 'show_product_card' });
console.log(tools.map((tool) => tool.name));

await client.agents.greetingPresets.put(agentId, 'returning', {
  texts: { ar: 'أهلا بعودتك يا {{ customer_name }}', en: 'Welcome back, {{ customer_name }}' },
  isDefault: true,
});
for (const usage of await client.agents.variables.usage(agentId)) console.log(usage.name, usage.usedIn);
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova();
const agentId = 'agt_...';

await client.agents.clientTools.create(
  agentId,
  name: 'show_product',
  description:
      'Shows a product card in the app when the caller asks about a product.',
  parameters: [
    {'name': 'product_id', 'type': 'string', 'required': true},
  ],
  timeoutSeconds: 10,
);
final tools = await client.agents.clientTools
    .update(agentId, 'show_product', newName: 'show_product_card');
print([for (final tool in tools) tool.name]);

await client.agents.greetingPresets.put(
  agentId,
  'returning',
  texts: {
    'ar': 'أهلا بعودتك يا {{ customer_name }}',
    'en': 'Welcome back, {{ customer_name }}',
  },
  isDefault: true,
);
for (final usage in await client.agents.variables.usage(agentId)) {
  print('${usage.name} ${usage.usedIn}');
}
client.close();
```

## Conversations and transcripts

- `agents.conversations.list()` returns the agent's conversations on every channel, newest first. Iterating the page continues through the next pages; in Dart, `listAll()` pages through them all.
- `agents.conversations.get(agent_id, session_id)` returns one with its numbers, variables, tags and workflow path. A conversation is named by the ID of the session that made it.
- `agents.conversations.transcript()` returns the newest `limit` messages, oldest first within the list. To read further back, pass the `created_at` (`createdAt`) of the oldest message you have as `before`.
- `agents.conversations.recording()` returns a signed link to the call recording, valid for 15 minutes. **The link is a credential:** don't log it, and ask again when it expires.
- `agents.test_runs.list()` returns the latest `limit` test runs (2 by default, at most 10), newest first, as a list (no paging). `agents.test_runs.get(agent_id, test_run_id)` returns one run with its messages.

**Python**

```python
from echonova import EchoNova

client = EchoNova()
agent_id = "agt_..."

for conversation in client.agents.conversations.list(agent_id, limit=50):
    print(conversation.id, conversation.channel, conversation.status, conversation.started_at)

session_id = "..."  # a conversation's id
messages = client.agents.conversations.transcript(agent_id, session_id, limit=50)
while messages and messages[0].created_at:
    older = client.agents.conversations.transcript(agent_id, session_id, limit=50, before=messages[0].created_at)
    if not older:
        break
    messages = older + messages
for message in messages:
    print(message.sender, message.text)
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const agentId = 'agt_...';

for await (const conversation of client.agents.conversations.list(agentId, { limit: 50 })) {
  console.log(conversation.id, conversation.channel, conversation.status, conversation.startedAt);
}

const sessionId = '...'; // a conversation's id
let messages = await client.agents.conversations.transcript(agentId, sessionId, { limit: 50 });
while (messages.length > 0 && messages[0]?.createdAt) {
  const older = await client.agents.conversations.transcript(agentId, sessionId, {
    limit: 50,
    before: messages[0].createdAt,
  });
  if (older.length === 0) break;
  messages = [...older, ...messages];
}
for (const message of messages) console.log(message.sender, message.text);
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova();
const agentId = 'agt_...';

await for (final conversation
    in client.agents.conversations.listAll(agentId, limit: 50)) {
  print('${conversation.id} ${conversation.channel} ${conversation.status}');
}

const sessionId = '...'; // a conversation's id
var messages = await client.agents.conversations
    .transcript(agentId, sessionId, limit: 50);
while (messages.isNotEmpty && messages.first.createdAt != null) {
  final older = await client.agents.conversations.transcript(agentId, sessionId,
      limit: 50, before: messages.first.createdAt);
  if (older.isEmpty) break;
  messages = [...older, ...messages];
}
for (final message in messages) {
  print('${message.sender} ${message.text}');
}
client.close();
```

## Voices and models

- `agent_voices.list()` returns the EchoNova voices and the workspace's cloned voices. `dialect`, `gender` and `q` (part of the name) narrow the list; read the dialects from the voices themselves. Pass a voice's `id` as `voice_id` in an agent's `voices`.
- `llm.models()` returns the language models an agent can use. Pass a model's `model` as `llm_model`.
- `llm.estimate(model=...)` returns what one model costs this workspace in credits: per minute of a voice call and per million tokens. The prices are `None` (`null`) when the workspace has no usable rate card.

**Python**

```python
from echonova import EchoNova

client = EchoNova()  # a key with agents:read

for voice in client.agent_voices.list(gender="female"):
    print(voice.id, voice.name, voice.dialect, voice.language)

for model in client.llm.models():
    print(model.model, model.label)
    if model.model:
        print(client.llm.estimate(model=model.model).credits_per_minute)
```

**TypeScript**

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova(); // a key with agents:read

for await (const voice of client.agentVoices.list({ gender: 'female' })) {
  console.log(voice.id, voice.name, voice.dialect, voice.language);
}

for (const model of await client.llm.models()) {
  const estimate = await client.llm.estimate({ model: model.model });
  console.log(model.model, model.label, estimate.creditsPerMinute);
}
```

**Dart**

```dart
import 'package:echonova_ai/echonova_ai.dart';

final client = EchoNova(); // a key with agents:read

await for (final voice in client.agentVoices.listAll(gender: 'female')) {
  print('${voice.id} ${voice.name} ${voice.dialect} ${voice.language}');
}

for (final model in await client.llm.models()) {
  final id = model.model;
  if (id == null) continue;
  final estimate = await client.llm.estimate(model: id);
  print('$id ${model.label} ${estimate.creditsPerMinute}');
}
client.close();
```

## See also

- [Agents and widgets](agents-and-widgets.md): start a live session with an agent, and widget tickets.
- [Errors](errors.md): what each error means, what the SDK retries, and `may_have_executed`.
- The [EchoNova API docs](https://echonova.ai/docs/developers) are the reference for every field, limit and default.

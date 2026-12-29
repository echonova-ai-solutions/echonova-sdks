// A voice call with an agent, through your own backend proxy.
//
// The proxy holds the API key and forwards the agent session routes; see
// proxy-examples/ in the repository. Run with
//   flutter run --dart-define=PROXY_URL=https://your-proxy.example \
//     --dart-define=AGENT_ID=agt_...
import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';

Future<AgentCall> startInterview({
  required Future<String> Function() userToken,
  required void Function(String questionId) showQuestion,
  required void Function(String speaker, String text) showLine,
  required void Function(String status) showStatus,
}) async {
  final client = EchoNova.proxy(
    baseUrl: Uri.parse(const String.fromEnvironment('PROXY_URL')),
    auth: () async => {'Authorization': 'Bearer ${await userToken()}'},
  );

  final call = await client.agents.sessions.connect(
    const String.fromEnvironment('AGENT_ID'),
    onProgress: (step) => showStatus(switch (step) {
      CallProgress.connecting => 'Connecting…',
      CallProgress.joiningCall => 'Joining the call…',
      CallProgress.agentJoined => 'The agent joined…',
      CallProgress.agentReady => 'Ready',
    }),
    config: AgentSessionConfig(
      clientTools: [
        // The agent waits for these answers.
        ClientTool('save_answer', (params) async {
          // Store params['question_id'] and params['text'] in your app.
          return {'saved': true};
        }),
        ClientTool('get_next_question', (_) => {'id': 'q2', 'text': '...'}),
        // These arrive as ToolCalled events; the agent doesn't wait.
        const ClientTool.event('show_question'),
        const ClientTool.event('show_reaction'),
      ],
    ),
  );

  call.events.listen((event) {
    switch (event) {
      case UserTranscript(:final text, isFinal: true):
        showLine('user', text);
      case AgentTranscript(:final text, isFinal: true):
        showLine('agent', text);
      case ToolCalled(name: 'show_question', :final parameters):
        showQuestion('${parameters['question_id']}');
      case CallEnded(:final reason):
        showLine('system', 'Call ended: ${reason.value}');
      default:
        break;
    }
  });
  return call; // later: await call.hangUp();
}

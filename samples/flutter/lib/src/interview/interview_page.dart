/// The interview screen: a voice call with an agent that asks questions,
/// shows them on screen and saves the answers through client tools.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'interview_call.dart';
import 'interview_controller.dart';

/// The interview screen.
class InterviewPage extends StatefulWidget {
  /// Creates the screen.
  const InterviewPage({super.key, required this.controller});

  /// The screen's state.
  final InterviewController controller;

  @override
  State<InterviewPage> createState() => _InterviewPageState();
}

class _InterviewPageState extends State<InterviewPage> {
  late final TextEditingController _proxyUrl;
  late final TextEditingController _token;
  late final TextEditingController _agentId;

  InterviewController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _proxyUrl = TextEditingController(text: _c.settings.proxyUrl);
    _token = TextEditingController(text: _c.settings.demoToken);
    _agentId = TextEditingController(text: _c.settings.agentId);
  }

  @override
  void dispose() {
    _proxyUrl.dispose();
    _token.dispose();
    _agentId.dispose();
    super.dispose();
  }

  void _start() {
    _c.settings = InterviewSettings(
      proxyUrl: _proxyUrl.text,
      demoToken: _token.text,
      agentId: _agentId.text,
    );
    unawaited(_c.start());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final theme = Theme.of(context);
        final busy =
            _c.status == InterviewStatus.connecting ||
            _c.status == InterviewStatus.live;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ExpansionTile(
              key: const Key('connection'),
              title: const Text('Connection'),
              subtitle: Text(
                _c.settings.agentId.isEmpty
                    ? 'Set the agent ID'
                    : _c.settings.agentId,
              ),
              initiallyExpanded: _c.settings.agentId.isEmpty,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                TextField(
                  key: const Key('proxyUrl'),
                  controller: _proxyUrl,
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: 'Proxy URL'),
                  keyboardType: TextInputType.url,
                ),
                TextField(
                  key: const Key('demoToken'),
                  controller: _token,
                  enabled: !busy,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Proxy demo token (not an API key)',
                  ),
                ),
                TextField(
                  key: const Key('agentId'),
                  controller: _agentId,
                  enabled: !busy,
                  decoration: const InputDecoration(
                    labelText: 'Agent ID (agt_…)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _StatusLine(controller: _c)),
                IconButton(
                  key: const Key('mic'),
                  tooltip: _c.micOn ? 'Mute' : 'Unmute',
                  onPressed: _c.status == InterviewStatus.live
                      ? _c.toggleMicrophone
                      : null,
                  icon: Icon(_c.micOn ? Icons.mic : Icons.mic_off),
                  color: _c.micOn ? theme.colorScheme.primary : null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_c.status == InterviewStatus.live ||
                _c.status == InterviewStatus.ended)
              FilledButton.tonalIcon(
                key: const Key('hangUp'),
                onPressed: _c.status == InterviewStatus.live
                    ? _c.hangUp
                    : _start,
                icon: Icon(
                  _c.status == InterviewStatus.live
                      ? Icons.call_end
                      : Icons.replay,
                ),
                label: Text(
                  _c.status == InterviewStatus.live ? 'Hang up' : 'Start again',
                ),
              )
            else
              FilledButton.icon(
                key: const Key('start'),
                onPressed: busy ? null : _start,
                icon: const Icon(Icons.call),
                label: Text(busy ? 'Connecting…' : 'Start interview'),
              ),
            if (_c.error != null) ...[
              const SizedBox(height: 8),
              Text(
                _c.error!,
                key: const Key('error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            if (_c.silenceSecondsLeft != null) ...[
              const SizedBox(height: 8),
              Text(
                'Still there? The call ends in ${_c.silenceSecondsLeft} s of silence.',
                key: const Key('silence'),
              ),
            ],
            if (_c.question != null) ...[
              const SizedBox(height: 16),
              Card(
                key: const Key('question'),
                child: ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: Text(
                    '${_c.question!['text'] ?? _c.question!['question'] ?? _c.question}',
                  ),
                  subtitle: _c.question!['question_id'] == null
                      ? null
                      : Text('${_c.question!['question_id']}'),
                  trailing: _c.reaction == null
                      ? null
                      : Text(
                          _c.reaction!,
                          style: theme.textTheme.headlineSmall,
                        ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text('Transcript', style: theme.textTheme.titleMedium),
            if (_c.lines.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('The conversation shows here.'),
              ),
            for (final line in _c.lines)
              Align(
                alignment: line.fromUser
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  constraints: const BoxConstraints(maxWidth: 320),
                  decoration: BoxDecoration(
                    color: line.fromUser
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    line.text,
                    style: line.isFinal
                        ? null
                        : const TextStyle(fontStyle: FontStyle.italic),
                  ),
                ),
              ),
            if (_c.answers.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Saved answers: ${_c.answers.length}',
                key: const Key('answers'),
                style: theme.textTheme.titleSmall,
              ),
            ],
            const SizedBox(height: 16),
            ExpansionTile(
              key: const Key('eventLog'),
              title: Text('Event log (${_c.eventLog.length})'),
              children: [
                for (final entry in _c.eventLog.reversed)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(entry, style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.controller});

  final InterviewController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final text = switch (c.status) {
      InterviewStatus.idle => 'Not in a call',
      InterviewStatus.connecting => 'Connecting…',
      InterviewStatus.live => switch (c.agentState) {
        null => 'Waiting for the agent…',
        final state => 'Agent: ${state.name}',
      },
      InterviewStatus.ended => 'Call ended: ${c.endReason?.value ?? 'unknown'}',
    };
    return Text(text, key: const Key('status'));
  }
}

import 'package:flutter/material.dart';

import 'health_page.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final _api = const GuardianApi();
  late Future<Json> _data = _api.request('GET', '/api/assistant');
  bool _saving = false;

  void _refresh() {
    setState(() => _data = _api.request('GET', '/api/assistant'));
  }

  Future<void> _saveReview() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _api.request('POST', '/api/assistant/reviews', {});
      if (!mounted) return;
      _refresh();
      showMessage(context, 'Revue enregistrée.');
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Enregistrement non confirmé. Actualise la revue.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GuardianScreen(
      photo: true,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              Expanded(child: Text('Assistant', style: theme.textTheme.headlineLarge)),
              IconButton(
                onPressed: _saving ? null : _refresh,
                tooltip: 'Actualiser la revue',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ApiContent(
            future: _data,
            retry: _refresh,
            builder: (data) {
              final notes = (data['notes'] as List).cast<String>();
              final latest = data['latest_review'] as Json?;

              return Column(
                children: [
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.auto_awesome_outlined, color: copper, size: 32),
                        const SizedBox(height: 10),
                        Text('Revue de préparation', style: theme.textTheme.titleLarge),
                        const SizedBox(height: 8),
                        if (notes.isEmpty)
                          const Text('Aucun point relevé par les règles actuelles.'),
                        for (final note in notes)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.info_outline, color: ice),
                            title: Text(note),
                          ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _saving ? null : _saveReview,
                          icon: const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Enregistrement…' : 'Enregistrer la revue'),
                        ),
                      ],
                    ),
                  ),
                  if (latest != null) ...[
                    const SizedBox(height: 14),
                    GlassPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Dernière revue enregistrée', style: theme.textTheme.titleLarge),
                          const SizedBox(height: 6),
                          Text('${latest['recorded_at']} UTC',
                              style: const TextStyle(color: ice)),
                          const SizedBox(height: 8),
                          if ((latest['notes'] as List).isEmpty)
                            const Text('Aucune observation dans cette revue.'),
                          for (final note in latest['notes'] as List)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text('$note'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
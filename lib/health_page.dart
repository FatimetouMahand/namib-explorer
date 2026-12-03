import 'dart:async';

import 'package:flutter/material.dart';

import 'health_shared.dart';
export 'health_shared.dart';

const _rose = Color(0xFFFFB4CB);
const _lilac = Color(0xFFCDBAFF);
const _endpoint = '/api/health-readings';
const _activity = '/api/health-activity';
const _checkins = '/api/health-checkins';
const _reminderSeconds = 1800;

class HealthPage extends StatefulWidget {
  const HealthPage({super.key});

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage>
    with SingleTickerProviderStateMixin {
  final _api = const GuardianApi();
  late Future<Json> _readings = _api.request('GET', _endpoint);
  late Future<Json> _checkin = _api.request('GET', _checkins);
  late final AnimationController _glow = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 2000),
  )..repeat(reverse: true);
  Timer? _timer;
  bool _saving = false;
  bool _interaction = false;
  bool _reporting = false;

  Future<void> _reportActivity() async {
    if (_reporting ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final interaction = _interaction;
    _interaction = false;
    _reporting = true;
    try {
      await _api.request('POST', _activity, {'interaction': interaction});
    } catch (_) {
      _interaction = _interaction || interaction;
    } finally {
      _reporting = false;
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_reportActivity());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(_reportActivity());
      if (!_saving) setState(() => _checkin = _api.request('GET', _checkins));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _glow.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {
    _readings = _api.request('GET', _endpoint);
    _checkin = _api.request('GET', _checkins);
  });

  Future<void> _write(String method, String path, [Json? data]) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _api.request(method, path, data);
      if (!mounted) return;
      _refresh();
      showMessage(context, 'Modification enregistrée.');
    } catch (_) {
      if (mounted) showMessage(context, 'Enregistrement non confirmé. Actualise avant de réessayer.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit([Json? reading]) async {
    final draft = await showDialog<Json>(
      context: context,
      builder: (_) => _LightTheme(child: _MeasureDialog(reading: reading)),
    );
    if (!mounted || draft == null) return;
    if (reading == null) {
      await _write('POST', _endpoint, draft);
    } else {
      await _write('PUT', '$_endpoint/${reading['id']}', draft);
    }
  }

  Future<void> _delete(Json reading) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer cette mesure ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _write('DELETE', '$_endpoint/${reading['id']}');
    }
  }

  void _openAssistant() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _paper,
      builder: (_) => const _LightTheme(child: _FieldGuide()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        _interaction = true;
      },
      child: Stack(
      fit: StackFit.expand,
      children: [
        GuardianScreen(
          photo: true,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
            children: [
              Row(children: [
                const Icon(Icons.favorite_rounded, color: _rose, size: 29),
                const SizedBox(width: 10),
                const Expanded(child: Text('Santé',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: _saving ? null : _refresh,
                  icon: const Icon(Icons.refresh_rounded, color: ice),
                ),
              ]),
              const SizedBox(height: 12),
              FutureBuilder<Json>(future: _readings, builder: (context, snapshot) {
                final readings = (snapshot.data?['readings'] as List?)?.cast<Json>()
                    ?? const <Json>[];
                final latest = readings.isEmpty ? null : readings.first;
                final ready = snapshot.connectionState == ConnectionState.done &&
                    snapshot.hasData && !snapshot.hasError;
                final summary = snapshot.hasError
                    ? 'Mesures indisponibles'
                    : !ready
                        ? 'Chargement des mesures…'
                        : latest == null ? 'Aucune mesure' : _summary(latest);
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Dernière mesure saisie', style: TextStyle(color: _rose, fontSize: 12)),
                    const SizedBox(height: 5),
                    Text(summary,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    const SizedBox(height: 43, width: double.infinity,
                        child: CustomPaint(painter: _PulseTrace())),
                    const Text('Tracé illustratif', style: TextStyle(fontSize: 11)),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: _saving || !ready ? null : () => _edit(),
                      style: FilledButton.styleFrom(
                        backgroundColor: _rose, foregroundColor: const Color(0xFF412536),
                      ),
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('Ajouter une mesure'),
                    ),
                  ])),
                  const SizedBox(height: 14),
                  _presencePanel(),
                  const SizedBox(height: 14),
                  Text('Historique', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (snapshot.hasError)
                    TextButton(onPressed: _refresh, child: const Text('Réessayer')),
                  if (ready && readings.isEmpty)
                    const Text('Aucune mesure enregistrée.'),
                  for (final reading in readings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _Panel(child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.favorite_border, color: _rose),
                        title: Text(_summary(reading)),
                        subtitle: Text('${reading['recorded_at']} UTC'),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Actions sur la mesure',
                          enabled: !_saving,
                          onSelected: (action) {
                            if (action == 'edit') {
                              _edit(reading);
                            } else {
                              _delete(reading);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Modifier')),
                            PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                          ],
                        ),
                      )),
                    ),
                ]);
              }),
            ],
          ),
        ),
        SafeArea(child: Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AnimatedBuilder(
              animation: _glow,
              builder: (context, child) => Transform.scale(
                scale: MediaQuery.disableAnimationsOf(context) ? 1 : 1 + .07 * _glow.value,
                child: child,
              ),
              child: FloatingActionButton.small(
                heroTag: null,
                tooltip: 'Guide santé',
                onPressed: _openAssistant,
                backgroundColor: _lilac,
                foregroundColor: const Color(0xFF342451),
                shape: const CircleBorder(),
                child: const Icon(Icons.auto_awesome_rounded),
              ),
            ),
          ),
        )),
      ],
      ),
    );
  }

  Widget _presencePanel() {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Suivi de présence', style: TextStyle(
            color: ice, fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 5),
          FutureBuilder<Json>(
            future: _checkin,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text(
                  'Suivi indisponible. Vérifie que health_server.py est lancé, puis actualise.',
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Text('Vérification du suivi…');
              }
              final latest = snapshot.data?['latest'] as Json?;
              if (latest == null) return const Text('Aucune présence confirmée.');
              final due = (latest['age_seconds'] as num) >= _reminderSeconds;
              final status = due ? 'Nouvelle confirmation attendue' : 'Présence confirmée';
              return Text('$status · ${latest['recorded_at']} UTC');
            },
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _saving ? null : () => _write('POST', _checkins, {}),
            icon: const Icon(Icons.check_rounded, size: 17),
            label: const Text('Confirmer ma présence'),
          ),
        ],
      ),
    );
  }

  String _summary(Json reading) =>
      '${reading['pulse']} bpm · ${decimal(reading['temperature'] as num)} °C';
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(23),
      border: Border.all(color: const Color(0x55FFDFEA)),
      gradient: const LinearGradient(
        colors: [Color(0x94473143), Color(0xA9182A3A)],
      ),
    ),
    child: child,
  );
}

class _PulseTrace extends CustomPainter {
  const _PulseTrace();

  @override
  void paint(Canvas canvas, Size size) {
    const points = [
      Offset(0, .58), Offset(.22, .58), Offset(.29, .44), Offset(.34, .58),
      Offset(.41, .58), Offset(.45, .74), Offset(.51, .13), Offset(.56, .88),
      Offset(.61, .58), Offset(.72, .58), Offset(.78, .44), Offset(.85, .58),
      Offset(1, .58),
    ];
    final path = Path()..moveTo(0, size.height * .58);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx * size.width, point.dy * size.height);
    }
    canvas.drawPath(path, Paint()
      ..color = _rose
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_PulseTrace oldDelegate) => false;
}

class _FieldGuide extends StatefulWidget {
  const _FieldGuide();

  @override
  State<_FieldGuide> createState() => _FieldGuideState();
}

class _FieldGuideState extends State<_FieldGuide> {
  final _question = TextEditingController();
  String _answer = 'Choisis un sujet ou écris une question sur le terrain.';

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  void _ask(String input) {
    final text = input.trim().toLowerCase();
    if (text.isEmpty) return;
    bool has(List<String> words) => words.any(text.contains);

    var answer = 'Je peux répondre sur l’hydratation, la chaleur ou l’essoufflement. Reformule ta question ou choisis un sujet.';
    if (has(['confus', 'inconscient', 'perte de connaissance', 'ne respire',
      'pas respirer', 'étouff', 'douleur thorac', 'grosse difficulté', 'اختناق', 'فاقد الوعي'])) {
      answer = 'Une difficulté respiratoire sévère, une confusion soudaine ou une perte de connaissance nécessite une aide urgente. Contacte les secours locaux ou demande de l’aide par radio.';
    } else if (has(['respir', 'souffle', 'تنفس', 'التنفس'])) {
      answer = 'Si tu es essoufflé, arrête l’effort et repose-toi. Si la gêne est sévère, t’empêche de parler ou s’accompagne d’une oppression thoracique, contacte les secours. Si elle persiste ou revient, demande un avis médical.';
    } else if (has(['eau', 'soif', 'hydrat', 'boire', 'عطش', 'ماء'])) {
      answer = 'Prévois de l’eau potable, bois régulièrement et prévois des pauses à l’ombre. En période de chaleur, planifie l’effort aux heures les plus fraîches.';
    } else if (has(['chaud', 'chaleur', 'soleil', 'حرارة', 'الشمس'])) {
      answer = 'Privilégie les heures fraîches, fais des pauses à l’ombre et porte un chapeau. Si tu te sens mal dans la chaleur, arrête l’effort et mets-toi au frais. Une confusion soudaine ou une perte de connaissance est une urgence.';
    }

    setState(() => _answer = answer);
    _question.clear();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const CircleAvatar(
            backgroundColor: Color(0xFFF2E5FC),
            foregroundColor: Color(0xFF59397C),
            child: Icon(Icons.auto_awesome_rounded, size: 19),
          ),
          const SizedBox(width: 12),
          Text('Guide santé', style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 8),
        const Text('Conseils prédéfinis · sans connexion',
            style: TextStyle(color: Color(0xFF52435D))),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final topic in ['Hydratation', 'Chaleur', 'Respiration'])
            ActionChip(label: Text(topic), onPressed: () => _ask(topic)),
        ]),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFFF2EBFB),
            borderRadius: BorderRadius.circular(19),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _answer,
              style: const TextStyle(color: Color(0xFF2C2040), height: 1.45),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _question,
          textInputAction: TextInputAction.send,
          onSubmitted: _ask,
          decoration: InputDecoration(
            hintText: 'Ex. Comment rester hydraté ?',
            suffixIcon: IconButton(
              tooltip: 'Envoyer',
              onPressed: () => _ask(_question.text),
              icon: const Icon(Icons.send_rounded, color: Color(0xFF59397C)),
            ),
          ),
        ),
      ]),
    ),
  );
}

const _paper = Color(0xFFFFFAFD);

class _LightTheme extends StatelessWidget {
  const _LightTheme({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF795494),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF7F0F7),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFF795494)),
          ),
        ),
      ),
      child: child,
    );
  }
}

class _MeasureDialog extends StatefulWidget {
  const _MeasureDialog({required this.reading});
  final Json? reading;

  @override
  State<_MeasureDialog> createState() => _MeasureDialogState();
}

class _MeasureDialogState extends State<_MeasureDialog> {
  final _form = GlobalKey<FormState>();
  late final _pulse = TextEditingController(text: '${widget.reading?['pulse'] ?? ''}');
  late final _temperature = TextEditingController(
    text: '${widget.reading?['temperature'] ?? ''}'.replaceAll('.', ','),
  );
  late final _pulseField = EditField('pulse', 'Pouls', '', min: 1, max: 300, integer: true);
  late final _temperatureField = EditField('temperature', 'Température corporelle', '', min: 20, max: 50);

  @override
  void dispose() {
    _pulse.dispose();
    _temperature.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop<Json>({
      'pulse': _pulseField.parse(_pulse.text),
      'temperature': _temperatureField.parse(_temperature.text),
    });
  }

  Widget _input(EditField field, TextEditingController controller, IconData icon, String unit) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: !field.integer),
      textInputAction: field.integer ? TextInputAction.next : TextInputAction.done,
      onFieldSubmitted: field.integer ? null : (_) => _submit(),
      decoration: InputDecoration(
        labelText: field.label,
        suffixText: unit,
        prefixIcon: Icon(icon, color: const Color(0xFF9D416A)),
        errorMaxLines: 2,
      ),
      validator: (value) => field.parse(value ?? '') == null
          ? 'Valeur attendue : ${field.min} à ${field.max}.'
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _paper,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
      title: Row(children: [
        const CircleAvatar(
          backgroundColor: Color(0xFFFFE5EF),
          foregroundColor: Color(0xFF9D416A),
          child: Icon(Icons.favorite_rounded, size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(
          widget.reading == null ? 'Nouvelle mesure' : 'Modifier la mesure',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        )),
      ]),
      content: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _input(_pulseField, _pulse, Icons.monitor_heart_outlined, 'bpm'),
          const SizedBox(height: 12),
          _input(_temperatureField, _temperature, Icons.thermostat_outlined, '°C'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 17),
          label: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

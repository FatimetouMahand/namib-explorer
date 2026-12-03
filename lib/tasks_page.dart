import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'health_page.dart';

const _ink = Color(0xFF192E42);
const _navy = Color(0xFF243950);
const _sky = Color(0xFFC3E9FF);
const _paper = Color(0xFFFFFAF5);

typedef _Schedule = ({TimeOfDay? time, bool daily});

const _emptySchedule = (time: null, daily: false);

String _formatTime(TimeOfDay time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

_Schedule _scheduleFromTask(Json task) {
  final value = task['due_time'] as String?;
  if (value == null) return _emptySchedule;

  final parts = value.split(':');
  return (
    time: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
    daily: task['daily'] == true,
  );
}

Json _scheduleBody(_Schedule schedule) {
  final time = schedule.time;
  return {
    'due_time': time == null ? null : _formatTime(time),
    'daily': schedule.daily,
  };
}

@JS('window')
external JSObject get _window;

extension type _SpeechRecognition(JSObject _) implements JSObject {
  external set lang(String value);
  external set continuous(bool value);
  external set interimResults(bool value);
  external set onresult(JSFunction? callback);
  external set onerror(JSFunction? callback);
  external set onend(JSFunction? callback);
  external void start();
  external void stop();
  external void abort();
}

extension type _SpeechEvent(JSObject _) implements JSObject {
  external _SpeechResults get results;
}

extension type _SpeechResults(JSObject _) implements JSObject {
  external _SpeechResult item(int index);
}

extension type _SpeechResult(JSObject _) implements JSObject {
  external _SpeechAlternative item(int index);
}

extension type _SpeechAlternative(JSObject _) implements JSObject {
  external String get transcript;
}

class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  final _api = const GuardianApi();
  final _text = TextEditingController();

  late Future<Json> _data = _api.request('GET', '/api/dashboard');
  _SpeechRecognition? _speech;
  _Schedule _draftSchedule = _emptySchedule;
  bool _listening = false;
  bool _saving = false;
  bool _done = true;
  bool _arabic = false;
  String? _message;

  void _refresh() {
    setState(() => _data = _api.request('GET', '/api/dashboard'));
  }

  void _dictate() {
    if (_saving) return;

    final current = _speech;
    if (current != null) {
      current.stop();
      return;
    }

    final constructor =
        _window.getProperty<JSFunction?>('SpeechRecognition'.toJS) ??
        _window.getProperty<JSFunction?>('webkitSpeechRecognition'.toJS);

    if (constructor == null) {
      setState(() => _message = 'Dictée indisponible. Tu peux écrire la tâche.');
      return;
    }

    try {
      final speech = _SpeechRecognition(
        constructor.callAsConstructor<JSObject>(),
      );
      final before = _text.text.trim();

      speech.lang = _arabic ? 'ar-MR' : 'fr-FR';
      speech.continuous = false;
      speech.interimResults = false;

      speech.onresult = ((_SpeechEvent event) {
        if (!mounted || _speech != speech) return;
        final transcript = event.results.item(0).item(0).transcript.trim();
        if (transcript.isEmpty) return;

        final combined = before.isEmpty ? transcript : '$before $transcript';
        _text.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );

        setState(() {
          _message = combined.length > 80
              ? 'Raccourcis le texte à 80 caractères avant de sauvegarder.'
              : null;
        });
      }).toJS;

      speech.onerror = ((JSObject event) {
        if (!mounted || _speech != speech) return;
        final code = event.getProperty<JSString?>('error'.toJS)?.toDart;
        setState(() {
          _message = switch (code) {
            'not-allowed' => 'Autorise le microphone dans le navigateur.',
            'no-speech' => 'Aucune parole détectée. Tu peux réessayer.',
            'language-not-supported' => 'Cette langue est indisponible ici.',
            _ => 'La dictée a échoué. Tu peux écrire la tâche.',
          };
        });
      }).toJS;

      speech.onend = (() {
        if (!mounted || _speech != speech) return;
        setState(() {
          _speech = null;
          _listening = false;
        });
      }).toJS;

      setState(() {
        _speech = speech;
        _listening = true;
        _message = null;
      });
      speech.start();
    } catch (_) {
      setState(() {
        _speech = null;
        _listening = false;
        _message = 'Impossible de démarrer le microphone.';
      });
    }
  }

  Future<void> _write(
    String method,
    String path,
    Json payload, {
    bool clearDraft = false,
  }) async {
    if (_saving) return;

    setState(() {
      _saving = true;
      _message = null;
    });

    try {
      await _api.request(method, path, payload);
      if (!mounted) return;

      if (clearDraft) {
        _text.clear();
        _draftSchedule = _emptySchedule;
        showMessage(context, 'Tâche enregistrée.');
      }
      _refresh();
    } catch (error) {
      if (!mounted) return;

      final message = error is StateError
          ? '${error.message}'
          : 'Enregistrement non confirmé. Actualise la liste avant de réessayer.';

      if (clearDraft) {
        setState(() => _message = message);
      } else {
        showMessage(context, message);
        _refresh();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _chooseSchedule([Json? task]) async {
    if (_saving || _listening) return;

    final schedule = await showDialog<_Schedule>(
      context: context,
      builder: (_) => _ScheduleDialog(
        initial: task == null ? _draftSchedule : _scheduleFromTask(task),
      ),
    );
    if (!mounted || schedule == null) return;

    if (task == null) {
      setState(() => _draftSchedule = schedule);
      return;
    }

    await _write(
      'PUT',
      '/api/tasks/${task['id']}/schedule',
      _scheduleBody(schedule),
    );
  }

  void _saveDraft() {
    if (_saving || _listening) return;
    final label = _text.text.trim();

    if (label.isEmpty || label.length > 80) {
      setState(() => _message = 'Saisis une tâche de 1 à 80 caractères.');
      return;
    }

    FocusScope.of(context).unfocus();
    _write(
      'POST',
      '/api/tasks',
      {'label': label, 'done': _done, ..._scheduleBody(_draftSchedule)},
      clearDraft: true,
    );
  }

  @override
  void dispose() {
    final speech = _speech;
    if (speech != null) {
      speech.onresult = null;
      speech.onerror = null;
      speech.onend = null;
      speech.abort();
    }
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(30);

    return GuardianScreen(
      photo: true,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Row(
            children: [
              const Icon(Icons.checklist_rounded, color: _sky, size: 25),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Tâches',
                  style: TextStyle(
                    color: warmWhite,
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: _saving ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded, color: _sky),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 590),
              child: ClipRRect(
                borderRadius: corners,
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: corners,
                      border: Border.all(color: const Color(0x8FFFFFFF)),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xA8FFFAF5), Color(0xA0DDF1FF)],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(15, 16, 15, 22),
                          child: ApiContent(
                            future: _data,
                            retry: _refresh,
                            builder: _taskList,
                          ),
                        ),
                        _composer(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _taskList(Json data) {
    final tasks = (data['tasks'] as List).cast<Json>();
    final day = data['mission_day'] as String?;
    final completed = tasks.where((task) => task['done'] == 1).toList();
    final pending = tasks.where((task) => task['done'] != 1).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Préparation de la mission',
          style: TextStyle(
            color: _ink,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          '${completed.length} sur ${tasks.length} terminées',
          style: const TextStyle(color: _navy, fontSize: 12),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: tasks.isEmpty ? 0.0 : completed.length / tasks.length,
            color: const Color(0xFF2D718F),
            backgroundColor: const Color(0x423A617B),
            minHeight: 4,
          ),
        ),
        const SizedBox(height: 14),
        _group('Terminées', completed, 'Aucune tâche terminée.', day),
        const SizedBox(height: 11),
        _group('À faire', pending, 'Aucune tâche en attente.', day),
      ],
    );
  }

  Widget _group(String title, List<Json> tasks, String emptyText, String? day) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 6),
          child: Text(
            title,
            style: const TextStyle(
              color: _ink,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (tasks.isEmpty)
          Text(emptyText, style: const TextStyle(color: _navy, fontSize: 12)),
        for (final task in tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _taskRow(task, day),
          ),
      ],
    );
  }

  Widget _taskRow(Json task, String? day) {
    final done = task['done'] == 1;
    final label = '${task['label']}';
    final dueTime = task['due_time'] as String?;
    final daily = task['daily'] == true;
    final dueDay = task['due_day'] as String?;

    return Material(
      color: done ? const Color(0x67E5F5FF) : const Color(0x46FFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: const BorderSide(color: Color(0x70FFFFFF)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              checked: done,
              child: InkWell(
                onTap: _saving
                    ? null
                    : () => _write(
                          'PUT',
                          '/api/tasks/${task['id']}',
                          {'done': !done, if (day != null) 'mission_day': day},
                        ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(
                          color: Color(0x60376586),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.assignment_outlined,
                          color: _ink,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              textDirection: RegExp(r'[\u0600-\u06FF]')
                                      .hasMatch(label)
                                  ? TextDirection.rtl
                                  : TextDirection.ltr,
                              style: const TextStyle(
                                color: _ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (dueTime != null)
                              Text(
                                daily
                                    ? 'Tous les jours · $dueTime'
                                    : '${dueDay ?? ''} · $dueTime',
                                style: const TextStyle(color: _navy, fontSize: 11),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        done ? Icons.check_circle_rounded : Icons.circle_outlined,
                        color: done ? const Color(0xFF1D5878) : _navy,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Planifier cette tâche',
            onPressed: _saving || _listening ? null : () => _chooseSchedule(task),
            icon: Icon(daily ? Icons.repeat_rounded : Icons.schedule_rounded,
                color: _navy, size: 17),
          ),
        ],
      ),
    );
  }

  Widget _composer() {
    return Transform.translate(
      offset: const Offset(0, -9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 29),
                child: ClipPath(
                  clipper: const _DockShape(),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xA02D5275), Color(0xBE182D45)],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(15, 17, 15, 43),
                      child: _composerFields(),
                    ),
                  ),
                ),
              ),
              _microphone(),
            ],
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              _listening ? 'Arrêter la dictée' : 'Dicter la tâche',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _ink,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _composerFields() {
    final dueTime = _draftSchedule.time;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Nouvelle tâche',
                style: TextStyle(
                  color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _language(false, 'FR'),
            const SizedBox(width: 5),
            _language(true, 'العربية'),
          ],
        ),
        const SizedBox(height: 9),
        TextField(
          controller: _text,
          readOnly: _listening || _saving,
          minLines: 1,
          maxLines: 3,
          maxLength: 80,
          cursorColor: _ink,
          textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
          style: const TextStyle(color: _ink, fontSize: 13),
          decoration: InputDecoration(
            hintText: _arabic ? 'مثال: فحصت الراديو' : 'Ex. J’ai vérifié la radio',
            hintStyle: const TextStyle(color: Color(0xFF425A6E), fontSize: 12),
            counterStyle: const TextStyle(color: _sky, fontSize: 10),
            filled: true,
            fillColor: const Color(0xEAF4FBFF),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (_message != null || _listening)
          Text(
            _message ?? 'Je t’écoute… Appuie sur le micro pour terminer.',
            style: const TextStyle(color: _paper, fontSize: 11),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _saving || _listening ? null : () => _chooseSchedule(),
            style: TextButton.styleFrom(
              foregroundColor: _sky,
              backgroundColor: const Color(0x22FFFFFF),
            ),
            icon: const Icon(Icons.schedule_rounded, size: 16),
            label: Text(
              dueTime == null
                  ? 'Planifier'
                  : '${_formatTime(dueTime)}'
                    '${_draftSchedule.daily ? ' · Chaque jour' : ' · Aujourd’hui'}',
            ),
          ),
        ),
        SwitchListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Déjà réalisée',
            style: TextStyle(color: Colors.white, fontSize: 12),
          ),
          value: _done,
          onChanged: _saving ? null : (value) => setState(() => _done = value),
        ),
        FilledButton.icon(
          onPressed: _saving || _listening ? null : _saveDraft,
          style: FilledButton.styleFrom(
            backgroundColor: _paper,
            foregroundColor: _ink,
            minimumSize: const Size(0, 42),
            shape: const StadiumBorder(),
          ),
          icon: const Icon(Icons.check_rounded, size: 16),
          label: Text(
            _saving ? 'Enregistrement…' : (_done ? 'Terminé' : 'Ajouter à faire'),
          ),
        ),
      ],
    );
  }

  Widget _language(bool arabic, String label) {
    final selected = _arabic == arabic;

    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: _saving || _listening
            ? null
            : () => setState(() => _arabic = arabic),
        style: TextButton.styleFrom(
          foregroundColor: selected ? _ink : Colors.white,
          backgroundColor: selected ? _sky : const Color(0x30FFFFFF),
          minimumSize: const Size(42, 40),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          shape: const StadiumBorder(),
        ),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    );
  }

  Widget _microphone() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: _listening
              ? const [Color(0xFFFFE0CD), Color(0xFFF3A48E)]
              : const [Color(0xFFF4FCFF), Color(0xFF99CDEB)],
        ),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: _listening ? const Color(0x80F3A48E) : const Color(0x604A81AC),
            blurRadius: _listening ? 16 : 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: IconButton(
        tooltip: _listening ? 'Arrêter la dictée' : 'Dicter la tâche',
        onPressed: _saving ? null : _dictate,
        icon: Icon(
          _listening ? Icons.stop_rounded : Icons.mic_rounded,
          color: _ink,
          size: 26,
        ),
      ),
    );
  }
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({required this.initial});

  final _Schedule initial;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late TimeOfDay? _time = widget.initial.time;
  late bool _daily = widget.initial.daily;

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 6, minute: 15),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (mounted && time != null) setState(() => _time = time);
  }

  @override
  Widget build(BuildContext context) {
    final time = _time;

    return AlertDialog(
      title: const Text('Planifier la tâche'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule_rounded, color: _sky),
            title: Text(time == null ? 'Choisir une heure' : _formatTime(time)),
            subtitle: const Text('Heure de mission · UTC+2'),
            onTap: _pickTime,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tous les jours'),
            value: _daily,
            onChanged: time == null ? null : (value) => setState(() => _daily = value),
          ),
        ],
      ),
      actions: [
        if (widget.initial.time != null)
          TextButton(
            onPressed: () => Navigator.pop<_Schedule>(context, _emptySchedule),
            child: const Text('Retirer le planning'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: time == null
              ? null
              : () => Navigator.pop<_Schedule>(context, (time: time, daily: _daily)),
          child: const Text('Valider'),
        ),
      ],
    );
  }
}

class _DockShape extends CustomClipper<ui.Path> {
  const _DockShape();

  @override
  ui.Path getClip(Size size) {
    final x = size.width / 2;
    final y = size.height;
    const corner = 28.0;

    return ui.Path()
      ..moveTo(0, corner)
      ..quadraticBezierTo(0, 0, corner, 0)
      ..lineTo(size.width - corner, 0)
      ..quadraticBezierTo(size.width, 0, size.width, corner)
      ..lineTo(size.width, y)
      ..lineTo(x + 48, y)
      ..cubicTo(x + 30, y, x + 30, y - 33, x, y - 33)
      ..cubicTo(x - 30, y - 33, x - 30, y, x - 48, y)
      ..lineTo(0, y)
      ..close();
  }

  @override
  bool shouldReclip(covariant _DockShape oldClipper) => false;
}
import 'dart:ui';

import 'package:flutter/material.dart';

import 'health_page.dart';

const _muted = Color(0xFFE4E9EB);
const _pill = BorderRadius.all(Radius.circular(99));

class MissionPage extends StatefulWidget {
  const MissionPage({super.key});

  @override
  State<MissionPage> createState() => _MissionPageState();
}

class _MissionPageState extends State<MissionPage> {
  final _api = const GuardianApi();
  late Future<Json> _data = _api.request('GET', '/api/dashboard');
  bool _saving = false;

  void _refresh() {
    setState(() => _data = _api.request('GET', '/api/dashboard'));
  }

  Future<void> _update(String path, Json data) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _api.request('PUT', path, data);
      if (!mounted) return;
      _refresh();
      showMessage(context, 'Modification enregistrée.');
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Enregistrement non confirmé. Actualise la mission.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editMission(Json expedition) async {
    final draft = await editValues(context, 'Modifier la sortie', [
      EditField('title', 'Nom de la sortie', '${expedition['title']}'),
      EditField('departure', 'Départ', '${expedition['departure']}'),
      EditField('destination', 'Destination', '${expedition['destination']}'),
      EditField(
        'distance', 'Distance prévue · km', '${expedition['distance']}',
        min: 0, max: 10000,
      ),
    ]);
    if (mounted && draft != null) await _update('/api/mission', draft);
  }

  @override
  Widget build(BuildContext context) {
    return GuardianScreen(
      photo: true,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mission', style: TextStyle(
                      color: warmWhite, fontSize: 24, fontWeight: FontWeight.w700,
                    )),
                    Text('Expédition Namib', style: TextStyle(color: _muted, fontSize: 12)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: _saving ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded, color: ice, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ApiContent(future: _data, retry: _refresh, builder: _mission),
        ],
      ),
    );
  }

  Widget _mission(Json data) {
    final expedition = data['expedition'] as Json;
    final tasks = (data['tasks'] as List).cast<Json>();
    final completed = tasks.where((task) => task['done'] == 1).length;

    final portrait = _Glass(
      radius: const BorderRadius.only(
        topLeft: Radius.circular(84), topRight: Radius.circular(84),
        bottomLeft: Radius.circular(30), bottomRight: Radius.circular(30),
      ),
      child: Column(
        children: [
          const SizedBox(height: 4),
          const _Portrait(),
          const SizedBox(height: 12),
          Text(
            '${expedition['title']}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: warmWhite, fontSize: 22, fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${expedition['departure']} → ${expedition['destination']}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _saving ? null : () => _editMission(expedition),
            style: FilledButton.styleFrom(
              backgroundColor: copper,
              foregroundColor: const Color(0xFF30241E),
              minimumSize: const Size(0, 36),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: Text(_saving ? 'Enregistrement…' : 'Modifier la sortie'),
          ),
        ],
      ),
    );

    final route = _Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Heading(Icons.route_outlined, 'Trajet prévu', ice),
          const SizedBox(height: 4),
          Text(
            '${decimal(expedition['distance'] as num)} km',
            style: const TextStyle(color: copper, fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const SizedBox(
            width: double.infinity, height: 96,
            child: ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(18)),
              child: ColoredBox(
                color: Color(0x38101722),
                child: CustomPaint(painter: _RouteSketch()),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('Départ · ${expedition['departure']}', style: const TextStyle(fontSize: 12)),
          Text('Arrivée · ${expedition['destination']}', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 5),
          const Text('Tracé indicatif', style: TextStyle(color: _muted, fontSize: 11)),
        ],
      ),
    );

    final conditions = _Glass(
      radius: const BorderRadius.all(Radius.circular(40)),
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Heading(Icons.wb_sunny_outlined, 'Au départ', copper),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              _Reading(Icons.thermostat_outlined,
                  '${decimal(expedition['outside_temp'] as num)} °C', copper),
              _Reading(Icons.water_drop_outlined,
                  '${decimal(expedition['water'] as num)} L', ice),
              _Reading(Icons.bolt_outlined, '${expedition['battery']} %', copper),
            ],
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            return constraints.maxWidth >= 720
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: portrait),
                      const SizedBox(width: 14),
                      Expanded(child: Column(children: [
                        route, const SizedBox(height: 12), conditions,
                      ])),
                    ],
                  )
                : Column(children: [
                    portrait, const SizedBox(height: 12), route,
                    const SizedBox(height: 12), conditions,
                  ]);
          },
        ),
        const SizedBox(height: 12),
        _Glass(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Heading(Icons.checklist_rounded,
                  'Préparatifs · $completed/${tasks.length}', ice),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: _pill,
                child: LinearProgressIndicator(
                  value: tasks.isEmpty ? 0.0 : completed / tasks.length,
                  color: copper,
                  backgroundColor: Colors.white24,
                  minHeight: 4,
                ),
              ),
              const SizedBox(height: 10),
              if (tasks.isEmpty) const Text('Aucun préparatif enregistré.'),
              for (final task in tasks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _TaskButton(
                    label: '${task['label']}',
                    checked: task['done'] == 1,
                    onPressed: _saving ? null : () => _update(
                      '/api/tasks/${task['id']}',
                      {'done': task['done'] != 1},
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Glass extends StatelessWidget {
  const _Glass({
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(22)),
    this.padding = const EdgeInsets.all(15),
  });

  final Widget child;
  final BorderRadius radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          width: double.infinity,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: const Color(0x57FFFFFF)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x903D3029), Color(0xAF132536)],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Portrait extends StatelessWidget {
  const _Portrait();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 110,
      height: 110,
      padding: const EdgeInsets.all(3),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(colors: [copper, warmWhite, ice, copper]),
        boxShadow: [BoxShadow(color: Color(0x80F0B07D), blurRadius: 18)],
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/explorateur.jpg',
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          semanticLabel: 'Randonneur équipé pour le désert',
          errorBuilder: (context, error, trace) => const ColoredBox(
            color: Color(0xFF304556),
            child: Center(child: Icon(Icons.hiking_rounded, color: warmWhite, size: 48)),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.icon, this.text, this.color);
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Icon(icon, color: color, size: 18),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: const TextStyle(
        color: warmWhite, fontSize: 15, fontWeight: FontWeight.w600,
      ))),
    ]);
  }
}

class _Reading extends StatelessWidget {
  const _Reading(this.icon, this.value, this.color);
  final IconData icon;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0x4115212B), borderRadius: _pill),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 15),
          const SizedBox(width: 5),
          Text(value, style: const TextStyle(color: warmWhite, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _TaskButton extends StatelessWidget {
  const _TaskButton({
    required this.label, required this.checked, required this.onPressed,
  });

  final String label;
  final bool checked;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: checked,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: warmWhite,
          backgroundColor: checked ? const Color(0x363D7892) : const Color(0x4115212B),
          side: BorderSide(color: checked ? ice.withAlpha(120) : Colors.white24),
          minimumSize: const Size(double.infinity, 40),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          shape: const StadiumBorder(),
        ),
        child: Row(
          children: [
            Icon(
              checked ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
              color: checked ? ice : _muted,
              size: 17,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          ],
        ),
      ),
    );
  }
}

class _RouteSketch extends CustomPainter {
  const _RouteSketch();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final contour = Paint()
      ..color = const Color(0x37B6E3FA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < 6; i++) {
      final y = h * (.12 + i * .15);
      canvas.drawPath(
        Path()
          ..moveTo(0, y + 12)
          ..cubicTo(w * .28, y - 19, w * .56, y + 21, w, y - 14),
        contour,
      );
    }

    final start = Offset(w * .12, h * .75);
    final finish = Offset(w * .85, h * .22);
    final route = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(w * .37, h * .78, w * .22, h * .29, w * .48, h * .44)
      ..cubicTo(w * .69, h * .64, w * .61, h * .14, finish.dx, finish.dy);
    for (final (width, color) in [(8.0, const Color(0x50F0B07D)), (2.0, warmWhite)]) {
      canvas.drawPath(
        route,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    for (final (point, color) in [(start, ice), (finish, copper)]) {
      canvas.drawCircle(point, 8, Paint()..color = color.withAlpha(55));
      canvas.drawCircle(point, 4, Paint()..color = color);
    }
    final tangent = route.computeMetrics().first;
    final arrow = tangent.getTangentForOffset(tangent.length * .64);
    if (arrow != null) {
      canvas.save();
      canvas.translate(arrow.position.dx, arrow.position.dy);
      canvas.rotate(arrow.angle);
      canvas.drawPath(
        Path()..moveTo(6, 0)..lineTo(-4, -4)..lineTo(-2, 0)..lineTo(-4, 4)..close(),
        Paint()..color = copper,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RouteSketch oldDelegate) => false;
}

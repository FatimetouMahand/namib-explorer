import 'dart:ui';

import 'package:flutter/material.dart';

import 'field_browser_stub.dart'
    if (dart.library.js_interop) 'field_browser.dart' as browser;
import 'field_compass.dart';
import 'field_weather.dart';
import 'health_page.dart';
import 'resources_dialog.dart';

const _white = Color(0xFFFFFAF4);
const _muted = Color(0xFFE0EAF1);
const _glacier = Color(0xFFB1E3FF);
const _gold = Color(0xFFF9D38F);
const _peach = Color(0xFFFFBD99);
const _rose = Color(0xFFF6AEC3);
const _figures = [FontFeature.tabularFigures()];

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onMission,
    required this.onHealth,
  });

  final VoidCallback onMission;
  final VoidCallback onHealth;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _api = const GuardianApi();

  late Future<Json> _dashboard = _api.request('GET', '/api/dashboard');
  late Future<Json> _alerts = _api.request('GET', '/api/assistant');

  bool _saving = false;
  bool _locating = false;
  browser.FieldFix? _position;
  FieldWeather? _weather;
  String? _fieldError;

  Future<void> _updateLocation() async {
    if (_locating) return;

    setState(() {
      _locating = true;
      _fieldError = null;
      _position = null;
      _weather = null;
    });

    try {
      final position = await browser.locate();
      if (!mounted) return;
      setState(() => _position = position);

      final weather = await FieldWeather.load(position);
      if (!mounted) return;
      setState(() => _weather = weather);

      try {
        await _api.request('POST', '/api/assistant/weather', {
          'forecast': weather.forecast,
        });
        if (!mounted) return;
        setState(() => _alerts = _api.request('GET', '/api/assistant'));
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _fieldError = 'Météo chargée. Synchronisation avec l’assistant indisponible.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fieldError = _position == null
            ? 'Position indisponible. Vérifie les autorisations du navigateur.'
            : 'Météo indisponible. Réessaie avec une connexion Internet.';
      });
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _refresh() async {
    final request = _api.request('GET', '/api/dashboard');

    setState(() {
      _dashboard = request;
      _alerts = _api.request('GET', '/api/assistant');
    });

    try {
      await request;
    } catch (_) {
      // ApiContent affiche l’erreur et le bouton pour réessayer.
    }
  }

  Future<void> _editResources(Json expedition) async {
    if (_saving) return;

    final draft = await showResourcesDialog(context, expedition);
    if (!mounted || draft == null || _saving) return;

    setState(() => _saving = true);
    try {
      await _api.request('PUT', '/api/resources', draft);
      if (!mounted) return;

      showMessage(context, 'Ressources enregistrées.');
      await _refresh();
    } catch (_) {
      if (mounted) {
        showMessage(
          context,
          'Enregistrement non confirmé. Actualise avant de réessayer.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF294555)),
        Image.asset(
          'assets/namib.png',
          fit: BoxFit.cover,
          alignment: Alignment.centerRight,
          excludeFromSemantics: true,
          errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x99162430),
                Color(0x38162430),
                Color(0xB0162430),
              ],
            ),
          ),
        ),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(17, 16, 17, 22),
                  children: [
                    Row(
                      children: [
                        const _IconBadge(Icons.terrain_outlined, _glacier),
                        const SizedBox(width: 11),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Desert Guardian',
                                style: TextStyle(
                                  color: _white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -.45,
                                ),
                              ),
                              Text(
                                'Expédition Namib',
                                style: TextStyle(color: _muted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Actualiser',
                          onPressed: _saving ? null : _refresh,
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: _glacier,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _alertPanel(),
                    ApiContent(
                      future: _dashboard,
                      retry: _refresh,
                      builder: _buildDashboard,
                    ),
                    const SizedBox(height: 12),
                    _fieldPanel(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _alertPanel() {
    return FutureBuilder<Json>(
      future: _alerts,
      builder: (context, snapshot) {
        final notes = snapshot.data?['notes'] as List?;
        final message = snapshot.connectionState != ConnectionState.done
            ? 'Vérification en cours…'
            : snapshot.hasError
                ? 'Observations indisponibles · actualise pour réessayer.'
                : notes == null || notes.isEmpty
                    ? 'Aucun point relevé par les règles de préparation.'
                    : notes.map((note) => note.toString()).join('\n');

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _MetricCard(
            label: 'Observations de l’assistant',
            value: snapshot.hasError || notes == null || notes.isEmpty
                ? 'Revue de préparation'
                : '${notes.length} à consulter',
            detail: message,
            icon: Icons.info_outline_rounded,
            accent: _gold,
          ),
        );
      },
    );
  }

  Widget _fieldPanel() {
    final position = _position;
    final weather = _weather;

    return _GlassCard(
      accent: _glacier,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              _IconBadge(Icons.my_location_rounded, _glacier),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Position et météo',
                  style: TextStyle(color: _white, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (position != null)
            Text(
              '${position.latitude.toStringAsFixed(4)}°, '
              '${position.longitude.toStringAsFixed(4)}° · '
              '±${position.accuracy.round()} m',
              style: const TextStyle(color: _white, fontSize: 12),
            ),
          if (weather != null) ...[
            const SizedBox(height: 6),
            Text(
              'Maintenant · ${decimal(weather.current)} °C · ${weather.conditions}',
              style: const TextStyle(color: _white, fontSize: 12),
            ),
            Text(
              'Prévision à ${weather.nextHour} (heure locale) · '
              '${decimal(weather.next)} °C',
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
            const Text(
              'Source : Open-Meteo',
              style: TextStyle(color: _muted, fontSize: 11),
            ),
          ],
          if (_fieldError != null)
            Text(
              _fieldError!,
              style: const TextStyle(color: _peach, fontSize: 12),
            ),
          if (position == null && !_locating && _fieldError == null)
            const Text(
              'La position sert à demander la météo locale à Open-Meteo.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          TextButton.icon(
            onPressed: _locating ? null : _updateLocation,
            icon: const Icon(
              Icons.my_location_rounded,
              size: 16,
              color: _glacier,
            ),
            label: Text(
              _locating
                  ? 'Recherche en cours…'
                  : 'Actualiser ma position et la météo',
              style: const TextStyle(color: _glacier, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(Json data) {
    final expedition = data['expedition'] as Json;
    final tasks = (data['tasks'] as List).cast<Json>();
    final health = data['latest_health'] as Json?;
    final completed = tasks.where((task) => task['done'] == 1).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GlassCard(
          accent: _gold,
          onTap: widget.onMission,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const FieldCompass(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mission du jour',
                          style: TextStyle(color: _gold, fontSize: 11),
                        ),
                        Text(
                          '${expedition['title']}',
                          style: const TextStyle(
                            color: _white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.arrow_outward_rounded,
                    color: _gold,
                    size: 17,
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                '${expedition['departure']} → ${expedition['destination']}'
                ' · ${decimal(expedition['distance'] as num)} km',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
              const SizedBox(height: 9),
              Text(
                tasks.isEmpty
                    ? 'Aucun préparatif planifié'
                    : 'Préparatifs terminés · $completed/${tasks.length}',
                style: const TextStyle(
                  color: _white,
                  fontSize: 11,
                  fontFeatures: _figures,
                ),
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: tasks.isEmpty ? 0.0 : completed / tasks.length,
                  minHeight: 3,
                  color: _gold,
                  backgroundColor: const Color(0x33FFFFFF),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Vue d’ensemble',
                style: TextStyle(
                  color: _white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _saving ? null : () => _editResources(expedition),
              style: TextButton.styleFrom(
                foregroundColor: _glacier,
                textStyle: const TextStyle(fontSize: 11),
              ),
              icon: const Icon(Icons.tune_rounded, size: 15),
              label: Text(
                _saving ? 'Enregistrement…' : 'Modifier les ressources',
              ),
            ),
          ],
        ),
        _MetricCard(
          label: 'Eau restante',
          value: '${decimal(expedition['water'] as num)} L',
          icon: Icons.water_drop_outlined,
          accent: _glacier,
        ),
        const _GlassLink(),
        _MetricCard(
          label: 'Batterie',
          value: '${expedition['battery']} %',
          icon: Icons.bolt_outlined,
          accent: _gold,
        ),
        const _GlassLink(),
        _MetricCard(
          label: 'Air extérieur · saisie manuelle',
          value: '${decimal(expedition['outside_temp'] as num)} °C',
          icon: Icons.wb_sunny_outlined,
          accent: _peach,
        ),
        const _GlassLink(),
        _MetricCard(
          label: 'Dernière mesure de santé',
          value: health == null ? 'Aucun relevé' : '${health['pulse']} bpm',
          detail: health == null
              ? 'Ouvrir le suivi de santé'
              : '${decimal(health['temperature'] as num)} °C corporels',
          icon: Icons.favorite_border_rounded,
          accent: _rose,
          onTap: widget.onHealth,
          trailing: const Tooltip(
            message: 'Tracé décoratif',
            child: ExcludeSemantics(
              child: CustomPaint(
                size: Size(43, 23),
                painter: _PulseMark(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.detail,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _GlassCard(
      accent: accent,
      onTap: onTap,
      child: Row(
        children: [
          _IconBadge(icon, accent),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    fontFeatures: _figures,
                    letterSpacing: -.35,
                    height: 1.1,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    detail!,
                    style: const TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
          if (onTap != null) ...[
            const SizedBox(width: 5),
            Icon(Icons.chevron_right_rounded, color: accent, size: 16),
          ],
        ],
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({
    required this.accent,
    required this.child,
    this.onTap,
  });

  final Color accent;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(19);

    return ClipRRect(
      borderRadius: corners,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: corners,
              border: Border.all(color: const Color(0x43FFFFFF)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xA7233440),
                  Color.alphaBlend(
                    accent.withAlpha(23),
                    const Color(0xA01A2732),
                  ),
                ],
              ),
            ),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassLink extends StatelessWidget {
  const _GlassLink();

  @override
  Widget build(BuildContext context) {
    return const Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(left: 29),
        child: SizedBox(
          width: 2,
          height: 8,
          child: ColoredBox(color: Color(0x75DDF1FF)),
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge(this.icon, this.color);

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withAlpha(33),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Icon(icon, color: color, size: 18),
    );
  }
}

class _PulseMark extends CustomPainter {
  const _PulseMark();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final line = Path()
      ..moveTo(1, h * .58)
      ..lineTo(w * .23, h * .58)
      ..lineTo(w * .33, h * .42)
      ..lineTo(w * .42, h * .73)
      ..lineTo(w * .52, h * .16)
      ..lineTo(w * .62, h * .87)
      ..lineTo(w * .73, h * .48)
      ..lineTo(w * .82, h * .58)
      ..lineTo(w - 1, h * .58);

    canvas.drawPath(
      line,
      Paint()
        ..color = _rose.withAlpha(68)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = _rose
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _PulseMark oldDelegate) => false;
}
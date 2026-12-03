import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng;
import 'package:url_launcher/url_launcher.dart';

import 'field_compass.dart';
import 'health_page.dart';
import 'navigation_gps_stub.dart'
    if (dart.library.js_interop) 'navigation_gps_web.dart' as gps;

const _mapRoute = '/api/map/geographic';
const _motionRoute = '/api/health-motion';
const _namib = LatLng(-24.73, 15.30);
const _night = Color(0xFF080D13);
const _panel = Color(0xFF15202C);

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _api = const GuardianApi();
  final _map = MapController();
  final _clock = Stopwatch();
  final _distance = const Distance();
  final _track = <LatLng>[];

  late Future<Json> _plan = _api.request('GET', _mapRoute);

  StreamSubscription<gps.NavigationFix>? _watch;
  Timer? _timer;
  gps.NavigationFix? _fix;
  double _meters = 0;
  bool _ready = false;
  bool _following = true;
  bool _saving = false;
  String? _gpsMessage;

  bool _reportingMotion = false;
  bool? _moving;
  bool? _lastSentState;
  Duration? _lastSentAt;
  Duration? _lastReliableFixAt;
  LatLng? _motionAnchor;
  double? _motionAnchorAccuracy;
  Duration? _motionAnchorAt;
  int _trackingSession = 0;

  LatLng _position(gps.NavigationFix fix) {
    return LatLng(fix.latitude, fix.longitude);
  }

  LatLng _savedPosition(Json point) {
    return LatLng(
      (point['latitude'] as num).toDouble(),
      (point['longitude'] as num).toDouble(),
    );
  }

  void _reload() {
    setState(() => _plan = _api.request('GET', _mapRoute));
  }

  void _toggleGps() {
    if (_watch != null) {
      _stopGps('Suivi arrêté · dernière position affichée.');
      return;
    }

    setState(() {
      _trackingSession++;
      _track.clear();
      _clock.reset();
      _meters = 0;
      _fix = null;
      _following = true;
      _gpsMessage = 'Recherche du GPS…';
      _moving = null;
      _lastSentState = null;
      _lastSentAt = null;
      _lastReliableFixAt = null;
      _motionAnchor = null;
      _motionAnchorAccuracy = null;
      _motionAnchorAt = null;
    });

    _watch = gps.watchNavigation().listen(
      _receiveFix,
      onError: (Object error) {
        if (!mounted) return;

        final message = error is StateError
            ? '${error.message}'
            : 'GPS indisponible sur cet appareil.';
        _stopGps(message);
      },
    );

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_clock.isRunning) return;
      setState(() {});
      unawaited(_reportMotion());
    });
  }

  void _stopGps(String message) {
    _watch?.cancel();
    _watch = null;
    _timer?.cancel();
    _clock.stop();

    setState(() {
      _trackingSession++;
      _gpsMessage = message;
      _moving = null;
    });
  }

  void _receiveFix(gps.NavigationFix fix) {
    if (!mounted || _watch == null) return;
    if (!fix.latitude.isFinite || !fix.longitude.isFinite) return;

    final point = _position(fix);
    final firstFix = _fix == null;

    setState(() {
      _fix = fix;
      _gpsMessage = null;
      _clock.start();

      if (fix.accuracy.isFinite && fix.accuracy >= 0 && fix.accuracy <= 35) {
        if (_track.isEmpty) {
          _track.add(point);
        } else {
          final segment = _distance(_track.last, point);
          if (segment >= 8) {
            _meters += segment;
            _track.add(point);
          }
        }

        _recordMotionEvidence(fix, point);
      }
    });

    if (_ready && _following) {
      _map.move(point, firstFix ? 16 : _map.camera.zoom);
    }

    unawaited(_reportMotion());
  }

  void _recordMotionEvidence(gps.NavigationFix fix, LatLng point) {
    final now = _clock.elapsed;
    _lastReliableFixAt = now;

    final speed = fix.speed;
    if (speed != null && speed.isFinite && speed >= 0) {
      if (speed >= .8) {
        _moving = true;
      } else if (speed <= .3) {
        _moving = false;
      }
    }

    final anchor = _motionAnchor;
    final anchorTime = _motionAnchorAt;
    final anchorAccuracy = _motionAnchorAccuracy;

    if (anchor != null && anchorTime != null && anchorAccuracy != null) {
      final delta = _distance(anchor, point);
      final uncertainty = anchorAccuracy + fix.accuracy;
      final age = now - anchorTime;

      if (delta >= math.max(12.0, uncertainty)) {
        _moving = true;
      } else if (age >= const Duration(seconds: 25) &&
          (speed == null || !speed.isFinite || speed < 0)) {
        _moving = null;
      } else {
        return;
      }
    }

    _motionAnchor = point;
    _motionAnchorAccuracy = fix.accuracy;
    _motionAnchorAt = now;
  }

  Future<void> _reportMotion() async {
    final moving = _moving;
    final fixAt = _lastReliableFixAt;
    final sentAt = _lastSentAt;
    final now = _clock.elapsed;

    if (_watch == null ||
        _reportingMotion ||
        moving == null ||
        fixAt == null ||
        now - fixAt > const Duration(seconds: 30)) {
      return;
    }

    if (sentAt != null) {
      final delay = moving == _lastSentState
          ? const Duration(seconds: 45)
          : const Duration(seconds: 10);
      if (now - sentAt < delay) return;
    }

    final session = _trackingSession;
    _reportingMotion = true;
    _lastSentAt = now;

    try {
      await _api.request('POST', _motionRoute, {'moving': moving});
      if (mounted && session == _trackingSession) {
        _lastSentState = moving;
      }
    } catch (_) {
      // Un relevé récent permettra un nouvel essai après le délai prévu.
    } finally {
      _reportingMotion = false;
    }
  }

  void _recenter() {
    final fix = _fix;
    if (!_ready || fix == null) return;

    setState(() => _following = true);
    _map.move(_position(fix), 16);
  }

  Future<void> _savePoint(LatLng position, Json? expedition) async {
    if (_saving) return;

    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (value, title, icon) in [
              ('point', 'Ajouter un repère', Icons.push_pin_outlined),
              ('camp', 'Définir le camp de base', Icons.cabin_outlined),
              ('waypoint', 'Ajouter une étape au trajet', Icons.turn_right_rounded),
              ('destination', 'Définir la destination', Icons.flag_outlined),
            ])
              ListTile(
                leading: Icon(icon, color: ice),
                title: Text(title),
                onTap: () => Navigator.pop(sheetContext, value),
              ),
          ],
        ),
      ),
    );
    if (!mounted || kind == null) return;

    final initial = switch (kind) {
      'camp' => expedition?['departure']?.toString() ?? 'Camp de base',
      'destination' => expedition?['destination']?.toString() ?? 'Destination',
      _ => '',
    };

    final draft = await editValues(context, 'Enregistrer sur la carte', [
      EditField('label', 'Nom du point', initial),
    ]);

    if (!mounted || draft == null || _saving) return;

    setState(() => _saving = true);
    try {
      await _api.request('POST', _mapRoute, {
        'label': draft['label'],
        'latitude': position.latitude,
        'longitude': position.longitude,
        'kind': kind,
      });
      if (!mounted) return;

      _reload();
      showMessage(context, 'Point enregistré.');
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Enregistrement non confirmé. Actualise les repères.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearPlannedWaypoints() async {
    if (_saving) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Retirer les étapes du trajet ?'),
        content: const Text('Le camp, la destination et les repères sont conservés.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _saving) return;

    setState(() => _saving = true);
    try {
      await _api.request('DELETE', '$_mapRoute/waypoints');
      if (!mounted) return;

      _reload();
      showMessage(context, 'Étapes retirées du trajet.');
    } catch (_) {
      if (mounted) showMessage(context, 'Modification non confirmée.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  IconData _pointIcon(Object? kind) => switch (kind) {
    'camp' => Icons.cabin_outlined,
    'waypoint' => Icons.turn_right_rounded,
    'destination' => Icons.flag_outlined,
    _ => Icons.place_outlined,
  };

  String _elapsed() {
    final time = _clock.elapsed;
    String pad(int value) => value.toString().padLeft(2, '0');

    return '${pad(time.inHours)}:'
        '${pad(time.inMinutes.remainder(60))}:'
        '${pad(time.inSeconds.remainder(60))}';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _watch?.cancel();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    final speed = fix?.speed;
    final altitude = fix?.altitude;

    return ColoredBox(
      color: _night,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: FutureBuilder<Json>(
              future: _plan,
              builder: (context, snapshot) {
                final data = snapshot.data;
                final expedition = data?['expedition'] as Json?;
                final points =
                    (data?['points'] as List?)?.cast<Json>() ?? const <Json>[];
                final route = data?['planned_route'] as Json?;
                final routePoints =
                    (route?['points'] as List?)?.cast<Json>() ?? const <Json>[];
                final planned = routePoints.map(_savedPosition).toList();

                return ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.map_outlined, color: ice),
                        const SizedBox(width: 9),
                        const Expanded(
                          child: Text(
                            'Carte',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Actualiser les repères',
                          onPressed: _saving ? null : _reload,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    if (expedition != null)
                      Text(
                        '${expedition['title']} · '
                        '${decimal(expedition['distance'] as num)} km saisis',
                      ),
                    if (snapshot.hasError)
                      TextButton(
                        onPressed: _reload,
                        child: const Text('Repères indisponibles · Réessayer'),
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        _Stat(Icons.timer_outlined, 'Durée', _elapsed()),
                        _Stat(
                          Icons.speed_outlined,
                          'Vitesse GPS',
                          speed != null && speed.isFinite && speed >= 0
                              ? '${decimal(speed * 3.6)} km/h'
                              : '—',
                        ),
                        _Stat(
                          Icons.route_outlined,
                          'Distance GPS',
                          '${decimal(_meters / 1000)} km',
                        ),
                        _Stat(
                          Icons.terrain_outlined,
                          'Altitude GPS',
                          altitude != null && altitude.isFinite
                              ? '${altitude.round()} m'
                              : '—',
                        ),
                        _Stat(
                          Icons.directions_walk,
                          'Pas estimés',
                          _track.length >= 2
                              ? '${(_meters / .70).round()}'
                              : '—',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildMap(points, expedition, planned),
                    if (route != null) _plannedLegend(route),
                    const SizedBox(height: 8),
                    if (_gpsMessage != null) Text(_gpsMessage!),
                    if (fix != null)
                      Text(
                        '${fix.latitude.toStringAsFixed(5)}°, '
                        '${fix.longitude.toStringAsFixed(5)}° '
                        '· ±${fix.accuracy.isFinite ? fix.accuracy.round() : '—'} m',
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _toggleGps,
                          icon: Icon(
                            _watch == null ? Icons.gps_fixed : Icons.stop_rounded,
                          ),
                          label: Text(
                            _watch == null ? 'Démarrer le GPS' : 'Arrêter le suivi',
                          ),
                        ),
                        if (fix != null)
                          OutlinedButton.icon(
                            onPressed: _recenter,
                            icon: const Icon(Icons.my_location_rounded),
                            label: const Text('Me recentrer'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Appui long sur la carte pour enregistrer un repère. '
                      'Les pas sont estimés avec une longueur de 0,70 m.',
                      style: TextStyle(fontSize: 12, color: Color(0xFFBDC9D2)),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Repères enregistrés',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    if (points.isEmpty && snapshot.hasData)
                      const Text('Aucun repère géographique enregistré.'),
                    for (final point in points)
                      ListTile(
                        dense: true,
                        leading: Icon(_pointIcon(point['kind']), color: copper),
                        title: Text('${point['label']}'),
                        subtitle: point['kind'] == 'waypoint'
                            ? Text('Étape ${point['waypoint_order']}')
                            : null,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          if (!_ready) return;
                          setState(() => _following = false);
                          _map.move(_savedPosition(point), 16);
                        },
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _plannedLegend(Json route) {
    final kilometers = route['distance_km'] as num?;
    final steps = route['waypoint_count'] as int? ?? 0;

    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.alt_route_rounded, color: copper, size: 17),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  kilometers == null
                      ? 'Définis le camp et la destination pour afficher le trajet prévu.'
                      : 'Trajet prévu · ${decimal(kilometers)} km par segments',
                  style: const TextStyle(color: copper, fontSize: 12),
                ),
              ),
            ],
          ),
          if (_track.length >= 2)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Bleu : trace GPS parcourue',
                style: TextStyle(color: ice, fontSize: 12),
              ),
            ),
          if (steps > 0)
            TextButton.icon(
              onPressed: _saving ? null : _clearPlannedWaypoints,
              icon: const Icon(Icons.layers_clear_outlined, size: 16),
              label: const Text('Retirer les étapes du trajet'),
            ),
        ],
      ),
    );
  }

  Widget _buildMap(List<Json> points, Json? expedition, List<LatLng> planned) {
    final fix = _fix;
    final heading = fix?.heading;
    final headingDegrees =
        heading != null && heading.isFinite && heading >= 0 ? heading : null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 400,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _namib,
                initialZoom: 11,
                minZoom: 2,
                maxZoom: 19,
                backgroundColor: _panel,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapReady: () => _ready = true,
                onPositionChanged: (_, byGesture) {
                  if (byGesture && _following) {
                    setState(() => _following = false);
                  }
                },
                onLongPress: (_, point) => _savePoint(point, expedition),
              ),
              children: [
                ColorFiltered(
                  colorFilter: const ColorFilter.matrix([
                    -.18, -.57, -.06, 0, 233,
                    -.18, -.57, -.06, 0, 243,
                    -.18, -.57, -.06, 0, 255,
                    0, 0, 0, 1, 0,
                  ]),
                  child: TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    maxNativeZoom: 19,
                    userAgentPackageName: 'mr.supnum.namib_explorer',
                  ),
                ),
                if (planned.length >= 2 || _track.length >= 2)
                  PolylineLayer(
                    polylines: [
                      if (planned.length >= 2)
                        Polyline(
                          points: planned,
                          color: copper.withAlpha(220),
                          strokeWidth: 3,
                        ),
                      if (_track.length >= 2)
                        Polyline(
                          points: List<LatLng>.of(_track),
                          color: ice,
                          strokeWidth: 4,
                        ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    for (final point in points)
                      Marker(
                        point: _savedPosition(point),
                        height: 42,
                        width: 42,
                        child: Tooltip(
                          message: '${point['label']}',
                          child: Icon(
                            _pointIcon(point['kind']),
                            color: copper,
                            size: 28,
                            shadows: const [
                              Shadow(color: Colors.black, blurRadius: 8),
                            ],
                          ),
                        ),
                      ),
                    if (fix != null)
                      Marker(
                        point: _position(fix),
                        height: 42,
                        width: 42,
                        child: Tooltip(
                          message: headingDegrees == null
                              ? 'Position · cap indisponible'
                              : 'Position et cap de déplacement',
                          child: headingDegrees == null
                              ? const Icon(
                                  Icons.my_location_rounded,
                                  color: ice,
                                  size: 28,
                                )
                              : Transform.rotate(
                                  angle: headingDegrees * math.pi / 180,
                                  child: const CustomPaint(painter: _Arrow()),
                                ),
                        ),
                      ),
                  ],
                ),
                RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution(
                      'OpenStreetMap contributors',
                      onTap: () => launchUrl(
                        Uri.parse('https://www.openstreetmap.org/copyright'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const Positioned(top: 10, right: 10, child: FieldCompass()),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.label, this.value);

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF304451)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: ice, size: 16),
          const SizedBox(width: 7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: ice, fontSize: 10)),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Arrow extends CustomPainter {
  const _Arrow();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final tip = center.translate(0, -16);
    final left = center.translate(-10, 11);
    final right = center.translate(10, 11);
    final notch = center.translate(0, 5);

    final outline = ui.Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(notch.dx, notch.dy)
      ..lineTo(right.dx, right.dy)
      ..close();

    canvas.drawShadow(outline, Colors.black, 5, false);

    for (final (wing, color) in [
      (left, const Color(0xFFE6FAFF)),
      (right, const Color(0xFF4A9EC6)),
    ]) {
      final face = ui.Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(wing.dx, wing.dy)
        ..lineTo(notch.dx, notch.dy)
        ..close();
      canvas.drawPath(face, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _Arrow oldDelegate) => false;
}
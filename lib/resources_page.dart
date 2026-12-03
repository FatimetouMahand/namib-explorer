import 'dart:ui';

import 'package:flutter/material.dart';

import 'health_page.dart';
import 'resources_dialog.dart';

const _muted = Color(0xFFDFEAF3);
const _sand = Color(0xFFFFDAB3);
const _gold = Color(0xFFFFCD86);

const _resources = [
  _Resource('water', 'Eau', 'L', Icons.water_drop_outlined, ice, false),
  _Resource('food', 'Nourriture', 'portions', Icons.restaurant_rounded, _sand, true),
  _Resource('battery', 'Batterie', '%', Icons.bolt_rounded, _gold, true),
];

class _Resource {
  const _Resource(this.key, this.label, this.unit, this.icon, this.color, this.integer);

  final String key;
  final String label;
  final String unit;
  final IconData icon;
  final Color color;
  final bool integer;

  bool get battery => key == 'battery';
  num get limit => battery ? 100 : 10000;

  String amount(num value) {
    final text = integer
        ? value.toInt().toString()
        : value.toStringAsFixed(3)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '')
            .replaceAll('.', ',');
    return '$text $unit';
  }
}

class ResourcesPage extends StatefulWidget {
  const ResourcesPage({super.key});

  @override
  State<ResourcesPage> createState() => _ResourcesPageState();
}

class _ResourcesPageState extends State<ResourcesPage> {
  final _api = const GuardianApi();
  late Future<Json> _data = _api.request('GET', '/api/resource-stock');
  bool _saving = false;

  void _refresh() {
    setState(() => _data = _api.request('GET', '/api/resource-stock'));
  }

  Future<void> _move(_Resource resource, num balance, bool adding) async {
    final minimum = resource.integer ? 1 : 0.001;
    final maximum = adding ? resource.limit - balance : balance;
    if (_saving || maximum < minimum) return;

    final verb = adding
        ? (resource.battery ? 'Recharger' : 'Ajouter')
        : 'Retirer';
    final draft = await showResourceMovementDialog(
      context,
      title: '$verb · ${resource.label}',
      icon: resource.icon,
      accent: resource.color,
      unit: resource.battery ? 'points de %' : resource.unit,
      minimum: minimum,
      maximum: resource.integer ? maximum.toInt() : maximum,
      integer: resource.integer,
    );
    if (!mounted || draft == null || _saving) return;

    setState(() => _saving = true);
    try {
      await _api.request('POST', '/api/resource-movements', {
        'resource': resource.key,
        'action': adding ? 'add' : 'consume',
        'quantity': draft['quantity'],
      });
      if (!mounted) return;
      _refresh();
      showMessage(context, 'Stock mis à jour.');
    } on StateError catch (error) {
      if (mounted) {
        _refresh();
        showMessage(context, '${error.message}');
      }
    } catch (_) {
      if (mounted) {
        _refresh();
        showMessage(context, 'Enregistrement non confirmé. Vérifie le solde avant de réessayer.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _card(_Resource resource, num balance) {
    final minimum = resource.integer ? 1 : 0.001;

    return _Glass(
      color: resource.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            _Badge(resource: resource),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(resource.label, style: const TextStyle(color: _muted, fontSize: 12)),
                Text(resource.amount(balance), style: TextStyle(
                  color: resource.color,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
              ],
            )),
            if (resource.battery)
              SizedBox.square(
                dimension: 37,
                child: CircularProgressIndicator(
                  value: (balance / 100).clamp(0.0, 1.0).toDouble(),
                  color: resource.color,
                  backgroundColor: Colors.white24,
                  strokeWidth: 3,
                  semanticsLabel: 'Niveau de batterie',
                ),
              ),
          ]),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Pill(
                color: resource.color,
                icon: resource.battery ? Icons.bolt_rounded : Icons.add_rounded,
                label: resource.battery ? 'Recharger' : 'Ajouter',
                onTap: !_saving && resource.limit - balance >= minimum
                    ? () => _move(resource, balance, true)
                    : null,
              ),
              _Pill(
                color: ice,
                icon: Icons.remove_rounded,
                label: 'Retirer',
                onTap: !_saving && balance >= minimum
                    ? () => _move(resource, balance, false)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _movement(Json entry) {
    final resource = _resources.firstWhere((item) => item.key == entry['resource']);
    final change = entry['change_amount'] as num;
    final sign = change >= 0 ? '+' : '−';

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _Badge(resource: resource, small: true),
      title: Text('${resource.label} · $sign${resource.amount(change.abs())}'),
      subtitle: Text(
        'Solde : ${resource.amount(entry['balance'] as num)}\n'
        '${entry['recorded_at']} UTC',
        style: const TextStyle(color: _muted, fontSize: 11),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GuardianScreen(
      photo: true,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(children: [
            const Icon(Icons.inventory_2_outlined, color: ice, size: 25),
            const SizedBox(width: 10),
            const Expanded(child: Text('Ressources', style: TextStyle(
              color: warmWhite, fontSize: 24, fontWeight: FontWeight.w700,
            ))),
            IconButton(
              tooltip: 'Actualiser le stock',
              onPressed: _saving ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded, color: ice),
            ),
          ]),
          const Text('Stock de l’expédition Namib', style: TextStyle(color: _muted)),
          const SizedBox(height: 14),
          ApiContent(
            future: _data,
            retry: _refresh,
            builder: (data) {
              final stock = data['stock'] as Json;
              final movements = (data['movements'] as List).cast<Json>();
              final empty = [
                for (final resource in _resources)
                  if (stock[resource.key] == 0) resource.label,
              ];

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (empty.isNotEmpty) ...[
                    _Glass(
                      color: _gold,
                      child: Row(children: [
                        const Icon(Icons.info_outline_rounded, color: _gold, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(
                          'Stock à zéro : ${empty.join(', ')}.',
                          style: const TextStyle(color: warmWhite, fontSize: 12),
                        )),
                      ]),
                    ),
                    const SizedBox(height: 10),
                  ],
                  LayoutBuilder(builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 770 ? 3 : 1;
                    final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final resource in _resources)
                          SizedBox(
                            width: width,
                            child: _card(resource, stock[resource.key] as num),
                          ),
                      ],
                    );
                  }),
                  const SizedBox(height: 14),
                  _Glass(
                    color: ice,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(children: [
                          Icon(Icons.history_rounded, size: 19, color: ice),
                          SizedBox(width: 8),
                          Expanded(child: Text('Derniers mouvements', style: TextStyle(
                            color: warmWhite, fontSize: 16, fontWeight: FontWeight.w700,
                          ))),
                        ]),
                        const SizedBox(height: 8),
                        if (movements.isEmpty)
                          const Text('Aucun mouvement enregistré.', style: TextStyle(color: _muted)),
                        for (final entry in movements) _movement(entry),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: color.withAlpha(80)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(color.withAlpha(22), const Color(0x951A2939)),
                const Color(0xBA152334),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.resource, this.small = false});

  final _Resource resource;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: small ? 31 : 40,
      height: small ? 31 : 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        color: resource.color.withAlpha(34),
        border: Border.all(color: resource.color.withAlpha(99)),
      ),
      child: Icon(resource.icon, color: resource.color, size: small ? 16 : 21),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.color,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: const Color(0x58111B28),
        foregroundColor: warmWhite,
        disabledForegroundColor: Colors.white54,
        side: BorderSide(color: color.withAlpha(onTap == null ? 55 : 110)),
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.fromLTRB(5, 4, 11, 4),
        shape: const StadiumBorder(),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 27,
          height: 27,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withAlpha(onTap == null ? 75 : 255),
            boxShadow: [
              if (onTap != null) BoxShadow(color: color.withAlpha(95), blurRadius: 8),
            ],
          ),
          child: Icon(icon, color: const Color(0xFF192635), size: 16),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
import 'dart:ui';

import 'package:flutter/material.dart';

import 'health_page.dart';

const _sky = Color(0xFFB6E3FA);
const _gold = Color(0xFFF9D38F);
const _peach = Color(0xFFFFBD99);

Future<Json?> showResourcesDialog(BuildContext context, Json expedition) {
  return _openDialog(context, 'Modifier les ressources', Icons.tune_rounded, [
    _ResourceInput(
      EditField('water', 'Eau restante', '${expedition['water']}',
          min: 0, max: 10000),
      Icons.water_drop_outlined, _sky, 'L',
    ),
    _ResourceInput(
      EditField('battery', 'Batterie', '${expedition['battery']}',
          min: 0, max: 100, integer: true),
      Icons.bolt_outlined, _gold, '%',
    ),
    _ResourceInput(
      EditField('outside_temp', 'Température extérieure',
          '${expedition['outside_temp']}', min: -100, max: 100),
      Icons.thermostat_outlined, _peach, '°C',
    ),
  ]);
}

Future<Json?> showResourceMovementDialog(
  BuildContext context, {
  required String title,
  required IconData icon,
  required Color accent,
  required String unit,
  required num minimum,
  required num maximum,
  required bool integer,
}) {
  return _openDialog(context, title, icon, [
    _ResourceInput(
      EditField('quantity', 'Quantité', '',
          min: minimum, max: maximum, integer: integer),
      icon, accent, unit,
    ),
  ]);
}

Future<Json?> _openDialog(
  BuildContext context,
  String title,
  IconData icon,
  List<_ResourceInput> inputs,
) {
  return showDialog<Json>(
    context: context,
    barrierColor: const Color(0x70101D27),
    builder: (_) => _ResourcesDialog(title: title, icon: icon, inputs: inputs),
  );
}

class _ResourceInput {
  const _ResourceInput(this.field, this.icon, this.color, this.unit);

  final EditField field;
  final IconData icon;
  final Color color;
  final String unit;
}

class _ResourcesDialog extends StatefulWidget {
  const _ResourcesDialog({
    required this.title,
    required this.icon,
    required this.inputs,
  });

  final String title;
  final IconData icon;
  final List<_ResourceInput> inputs;

  @override
  State<_ResourcesDialog> createState() => _ResourcesDialogState();
}

class _ResourcesDialogState extends State<_ResourcesDialog> {
  final _form = GlobalKey<FormState>();
  late final _controllers = [
    for (final input in widget.inputs)
      TextEditingController(text: input.field.initial.replaceAll('.', ',')),
  ];

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;

    Navigator.of(context).pop<Json>({
      for (var i = 0; i < widget.inputs.length; i++)
        widget.inputs[i].field.keyName:
            widget.inputs[i].field.parse(_controllers[i].text),
    });
  }

  Widget _field(int index) {
    final input = widget.inputs[index];
    final field = input.field;
    final last = index == widget.inputs.length - 1;
    final radius = BorderRadius.circular(16);

    return TextFormField(
      controller: _controllers[index],
      keyboardType: TextInputType.numberWithOptions(
        decimal: !field.integer,
        signed: (field.min ?? 0) < 0,
      ),
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _save() : null,
      style: const TextStyle(color: warmWhite, fontSize: 15),
      decoration: InputDecoration(
        labelText: field.label,
        labelStyle: const TextStyle(color: Color(0xFFE0EBF5), fontSize: 13),
        floatingLabelStyle: TextStyle(color: input.color),
        suffixText: input.unit,
        suffixStyle: TextStyle(color: input.color),
        prefixIcon: Icon(input.icon, color: input.color, size: 19),
        filled: true,
        fillColor: const Color(0x55142130),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: const BorderSide(color: Color(0x55FFFFFF)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: input.color),
        ),
        errorMaxLines: 2,
      ),
      validator: (value) => field.parse(value ?? '') == null
          ? 'Valeur attendue : ${field.min} à ${field.max}.'
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(27);
    final accent = widget.inputs.first.color;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      constraints: const BoxConstraints(maxWidth: 400),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 13, sigmaY: 13),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: const Color(0x55FFFFFF)),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xD1324759), Color(0xEA172636)],
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      CircleAvatar(
                        backgroundColor: accent.withAlpha(42),
                        foregroundColor: accent,
                        child: Icon(widget.icon, size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(
                        widget.title,
                        style: const TextStyle(
                          color: warmWhite, fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      )),
                      IconButton(
                        tooltip: 'Fermer',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: warmWhite),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    for (var i = 0; i < widget.inputs.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _field(i),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Annuler'),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: const Color(0xFF172D3D),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: _save,
                            icon: const Icon(Icons.check_rounded, size: 17),
                            label: const Text('Enregistrer'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
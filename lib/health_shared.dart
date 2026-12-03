import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

const copper = Color(0xFFF0B07D);
const ice = Color(0xFFB6E3FA);
const warmWhite = Color(0xFFFFFAF4);

String decimal(num value) => value.toStringAsFixed(1).replaceAll('.', ',');

class GuardianApi {
  const GuardianApi();

  static const base = String.fromEnvironment(
    'GUARDIAN_API_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  Future<Json> request(String method, String path, [Json? data]) async {
    final url = Uri.parse('$base$path');
    const headers = {'Content-Type': 'application/json'};

    final response = await (switch (method) {
      'GET' => http.get(url),
      'POST' => http.post(url, headers: headers, body: jsonEncode(data)),
      'PUT' => http.put(url, headers: headers, body: jsonEncode(data)),
      'DELETE' => http.delete(url),
      _ => throw ArgumentError.value(method, 'method'),
    }).timeout(const Duration(seconds: 8));

    final payload = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('${payload['error'] ?? 'Requête refusée.'}');
    }
    return payload;
  }
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(26);

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: const Color(0x54FFFAF4)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xB14E3931), Color(0xC91B3041)],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class GuardianScreen extends StatelessWidget {
  const GuardianScreen({
    super.key,
    required this.child,
    this.photo = false,
  });

  final Widget child;
  final bool photo;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF694B3C),
                Color(0xFF25394B),
                Color(0xFF15232F),
              ],
            ),
          ),
        ),
        if (photo)
          Image.asset(
            'assets/namib.png',
            fit: BoxFit.cover,
            alignment: Alignment.centerRight,
            excludeFromSemantics: true,
            errorBuilder: (context, error, stackTrace) =>
                const SizedBox.shrink(),
          ),
        if (photo)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xA91C2730),
                  Color(0x301C2730),
                  Color(0xD51C2730),
                ],
              ),
            ),
          ),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

class ApiContent extends StatelessWidget {
  const ApiContent({
    super.key,
    required this.future,
    required this.retry,
    required this.builder,
  });

  final Future<Json> future;
  final VoidCallback retry;
  final Widget Function(Json) builder;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Json>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }

        final data = snapshot.data;
        if (snapshot.hasError || data == null) {
          return GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Connexion au serveur impossible.'),
                TextButton(
                  onPressed: retry,
                  child: const Text('Réessayer'),
                ),
              ],
            ),
          );
        }

        return builder(data);
      },
    );
  }
}

class EditField {
  const EditField(
    this.keyName,
    this.label,
    this.initial, {
    this.min,
    this.max,
    this.integer = false,
  });

  final String keyName;
  final String label;
  final String initial;
  final num? min;
  final num? max;
  final bool integer;

  Object? parse(String input) {
    final value = input.trim();
    final lower = min;
    final upper = max;

    if (lower == null && upper == null && !integer) {
      return value.isNotEmpty && value.length <= 80 ? value : null;
    }

    final parsed = integer
        ? int.tryParse(value)
        : double.tryParse(value.replaceAll(',', '.'));

    if (parsed == null ||
        !parsed.isFinite ||
        (lower != null && parsed < lower) ||
        (upper != null && parsed > upper)) {
      return null;
    }

    return parsed;
  }
}

Future<Json?> editValues(
  BuildContext context,
  String title,
  List<EditField> fields,
) {
  return showDialog<Json>(
    context: context,
    builder: (_) => _EditDialog(title: title, fields: fields),
  );
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.title, required this.fields});

  final String title;
  final List<EditField> fields;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  final _form = GlobalKey<FormState>();
  late final _controllers = [
    for (final field in widget.fields)
      TextEditingController(text: field.initial),
  ];

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;

    Navigator.of(context).pop<Json>({
      for (var i = 0; i < widget.fields.length; i++)
        widget.fields[i].keyName:
            widget.fields[i].parse(_controllers[i].text),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.fields.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: _controllers[i],
                    decoration: InputDecoration(
                      labelText: widget.fields[i].label,
                    ),
                    keyboardType: widget.fields[i].min == null &&
                            widget.fields[i].max == null &&
                            !widget.fields[i].integer
                        ? TextInputType.text
                        : TextInputType.numberWithOptions(
                            decimal: !widget.fields[i].integer,
                            signed: (widget.fields[i].min ?? 0) < 0,
                          ),
                    validator: (value) {
                      final field = widget.fields[i];
                      if (field.parse(value ?? '') != null) return null;
                      if (field.min != null && field.max != null) {
                        final type = field.integer ? 'un entier' : 'un nombre';
                        return 'Saisis $type entre ${field.min} et ${field.max}.';
                      }
                      return 'Vérifie la valeur saisie.';
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
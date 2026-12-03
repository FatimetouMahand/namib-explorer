import 'dart:convert';

import 'package:http/http.dart' as http;

import 'field_browser_stub.dart'
    if (dart.library.js_interop) 'field_browser.dart' as browser;

class FieldWeather {
  const FieldWeather({
    required this.current,
    required this.next,
    required this.nextHour,
    required this.conditions,
    required this.forecast,
  });

  final double current;
  final double next;
  final String nextHour;
  final String conditions;
  final List<Map<String, dynamic>> forecast;

  static Future<FieldWeather> load(browser.FieldFix fix) async {
    final url = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': fix.latitude.toStringAsFixed(3),
      'longitude': fix.longitude.toStringAsFixed(3),
      'current': 'temperature_2m,weather_code',
      'hourly': 'temperature_2m,weather_code',
      'forecast_hours': '5',
      'timezone': 'auto',
    });

    final response = await http.get(url).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw StateError('Météo indisponible.');
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes))
        as Map<String, dynamic>;
    final current = data['current'] as Map<String, dynamic>;
    final hourly = data['hourly'] as Map<String, dynamic>;
    final times = (hourly['time'] as List).cast<String>();
    final temperatures = hourly['temperature_2m'] as List;
    final codes = hourly['weather_code'] as List;
    final currentTime = current['time'] as String;

    final forecast = <Map<String, dynamic>>[];
    double? nextTemperature;

    for (var i = 0; i < times.length; i++) {
      if (times[i].compareTo(currentTime) <= 0) continue;

      final temperature = temperatures[i];
      final code = codes[i];
      if (temperature is! num || code is! num) continue;

      nextTemperature ??= temperature.toDouble();
      forecast.add({'time': times[i], 'code': code.toInt()});
    }

    if (forecast.isEmpty || nextTemperature == null) {
      throw StateError('Prévision indisponible.');
    }

    final currentCode = (current['weather_code'] as num).toInt();

    return FieldWeather(
      current: (current['temperature_2m'] as num).toDouble(),
      next: nextTemperature,
      nextHour: (forecast.first['time'] as String).split('T').last,
      conditions: switch (currentCode) {
        0 => 'Ciel dégagé',
        1 || 2 || 3 => 'Nuages',
        45 || 48 => 'Brouillard',
        95 || 96 || 97 || 99 => 'Orage',
        >= 51 && <= 67 || 80 || 81 || 82 => 'Pluie',
        >= 71 && <= 77 || 85 || 86 => 'Neige',
        _ => 'Conditions variables',
      },
      forecast: forecast,
    );
  }
}
import 'dart:async';
import 'dart:js_interop';

import 'navigation_gps_stub.dart' show NavigationFix;
export 'navigation_gps_stub.dart' show NavigationFix;

@JS('navigator.geolocation')
external _Geolocation? get _geolocation;

extension type _Geolocation(JSObject _) implements JSObject {
  external int watchPosition(JSFunction success, JSFunction error, JSObject options);
  external void clearWatch(int id);
}

extension type _Position(JSObject _) implements JSObject {
  external _Coordinates get coords;
}

extension type _Coordinates(JSObject _) implements JSObject {
  external double get latitude;
  external double get longitude;
  external double get accuracy;
  external double? get speed;
  external double? get altitude;
  external double? get heading;
}

extension type _PositionError(JSObject _) implements JSObject {
  external int get code;
}

Stream<NavigationFix> watchNavigation() {
  int? watchId;
  _Geolocation? geo;
  final controller = StreamController<NavigationFix>();
  controller.onListen = () {
    try {
      geo = _geolocation;
      final service = geo;
      if (service == null) throw StateError('GPS indisponible dans ce navigateur.');
      watchId = service.watchPosition(
        ((_Position position) {
          final c = position.coords;
          controller.add((
            latitude: c.latitude, longitude: c.longitude, accuracy: c.accuracy,
            speed: c.speed, altitude: c.altitude, heading: c.heading,
          ));
        }).toJS,
        ((_PositionError error) {
          final message = switch (error.code) {
            1 => 'Autorise la localisation dans le navigateur.',
            3 => 'Le GPS met trop de temps à répondre.',
            _ => 'Position indisponible.',
          };
          controller.addError(StateError(message));
        }).toJS,
        <String, Object>{
          'enableHighAccuracy': true, 'timeout': 15000, 'maximumAge': 0,
        }.jsify() as JSObject,
      );
    } catch (error) {
      controller.addError(error);
    }
  };
  controller.onCancel = () {
    final id = watchId;
    if (id != null) geo?.clearWatch(id);
  };
  return controller.stream;
}

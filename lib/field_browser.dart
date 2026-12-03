import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

typedef FieldFix = ({double latitude, double longitude, double accuracy});

@JS('navigator')
external JSObject get _navigator;

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external void addEventListener(JSString type, JSFunction callback);
  external void removeEventListener(JSString type, JSFunction callback);
}

extension type _Geo(JSObject _) implements JSObject {
  external void getCurrentPosition(
    JSFunction success,
    JSFunction failure,
    JSObject options,
  );
}

extension type _Position(JSObject _) implements JSObject {
  external _Coordinates get coords;
}

extension type _Coordinates(JSObject _) implements JSObject {
  external double get latitude;
  external double get longitude;
  external double get accuracy;
}

extension type _Orientation(JSObject _) implements JSObject {
  external double? get alpha;
  external bool? get absolute;
}

Future<FieldFix> locate() async {
  final geo = _navigator.getProperty<JSObject?>('geolocation'.toJS);
  if (geo == null) throw UnsupportedError('GPS indisponible.');
  final result = Completer<FieldFix>();
  _Geo(geo).getCurrentPosition(
    ((_Position position) {
      final coords = position.coords;
      result.complete((
        latitude: coords.latitude,
        longitude: coords.longitude,
        accuracy: coords.accuracy,
      ));
    }).toJS,
    ((JSObject _) {
      result.completeError(StateError('Position inaccessible.'));
    }).toJS,
    <String, Object>{'enableHighAccuracy': true, 'timeout': 10000}
        .jsify() as JSObject,
  );
  return result.future.timeout(const Duration(seconds: 12));
}

Future<void> enableCompass() async {
  final sensor = _window.getProperty<JSObject?>('DeviceOrientationEvent'.toJS);
  if (sensor == null) throw UnsupportedError('Capteur indisponible.');
  final permission = sensor.getProperty<JSFunction?>('requestPermission'.toJS);
  if (permission == null) return;

  final request = sensor.callMethod<JSPromise<JSString>>(
    'requestPermission'.toJS,
    true.toJS,
  );
  if ((await request.toDart).toDart != 'granted') {
    throw StateError('Autorisation refusée.');
  }
}

Stream<double> get headings {
  final controller = StreamController<double>();
  final listener = ((_Orientation event) {
    final accuracy =
        event.getProperty<JSNumber?>('webkitCompassAccuracy'.toJS)?.toDartDouble;
    final apple =
        event.getProperty<JSNumber?>('webkitCompassHeading'.toJS)?.toDartDouble;
    if (apple != null && apple.isFinite && apple >= 0 &&
        (accuracy == null || accuracy >= 0)) {
      controller.add(apple % 360);
      return;
    }

    final alpha = event.alpha;
    if (event.absolute == true && alpha != null && alpha.isFinite) {
      controller.add((360 - alpha) % 360);
    }
  }).toJS;
  const events = ['deviceorientation', 'deviceorientationabsolute'];
  controller.onListen = () {
    for (final event in events) {
      _window.addEventListener(event.toJS, listener);
    }
  };
  controller.onCancel = () {
    for (final event in events) {
      _window.removeEventListener(event.toJS, listener);
    }
  };
  return controller.stream;
}
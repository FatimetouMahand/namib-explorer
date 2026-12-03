typedef FieldFix = ({double latitude, double longitude, double accuracy});

Future<FieldFix> locate() async => throw UnsupportedError('GPS indisponible.');

Future<void> enableCompass() async =>
    throw UnsupportedError('Boussole indisponible sur cette plateforme.');

Stream<double> get headings => const Stream.empty();
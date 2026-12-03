typedef NavigationFix = ({
  double latitude,
  double longitude,
  double accuracy,
  double? speed,
  double? altitude,
  double? heading,
});

Stream<NavigationFix> watchNavigation() =>
    Stream.error(UnsupportedError('Le suivi GPS est disponible dans le navigateur.'));
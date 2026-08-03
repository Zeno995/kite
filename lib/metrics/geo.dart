import 'dart:math';

const double _earthRadiusM = 6371000;

double _rad(double deg) => deg * pi / 180;

double haversineM(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = pow(sin(dLat / 2), 2) +
      cos(_rad(lat1)) * cos(_rad(lat2)) * pow(sin(dLon / 2), 2);
  return _earthRadiusM * 2 * atan2(sqrt(a), sqrt(1 - a));
}

double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final y = sin(_rad(lon2 - lon1)) * cos(_rad(lat2));
  final x = cos(_rad(lat1)) * sin(_rad(lat2)) -
      sin(_rad(lat1)) * cos(_rad(lat2)) * cos(_rad(lon2 - lon1));
  return (atan2(y, x) * 180 / pi + 360) % 360;
}

/// Differenza angolare assoluta minima tra due heading, in [0, 180].
double angleDiffDeg(double a, double b) {
  final d = (b - a + 540) % 360 - 180;
  return d.abs();
}

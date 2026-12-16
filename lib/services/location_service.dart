import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

class LocationLookupResult {
  final String? countryCode;
  final String? cityName;
  const LocationLookupResult.found(this.countryCode, this.cityName);
  const LocationLookupResult.notFound() : countryCode = null, cityName = null;
}

class LocationService {
  static Future<LocationLookupResult> detect() async {
    try {
      final res = await http
          .get(Uri.parse('https://ipwho.is/'))
          .timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return const LocationLookupResult.notFound();
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['success'] != true) return const LocationLookupResult.notFound();
      return LocationLookupResult.found(
        json['country_code'] as String?,
        json['city'] as String?,
      );
    } catch (_) {
      // Any failure (timeout, DNS, offline, malformed JSON) collapses to the
      // same "ask the user" outcome — never guess a default country.
      return const LocationLookupResult.notFound();
    }
  }
}

/// The phone's own GPS point (city-level accuracy), sent with trip searches
/// as `lat`/`lng` so the server ranks the nearest departure city first when
/// no city is chosen ("all of Saudi") — far more accurate than the IP guess
/// on mobile data. Never blocks a search: null until permission + a fix.
class GpsLocation {
  static final ValueNotifier<({double lat, double lng})?> point =
      ValueNotifier(null);
  static bool _started = false;

  /// `lat`/`lng` query params for the API (empty until a fix exists).
  static Map<String, dynamic> get query {
    final p = point.value;
    if (p == null) return const {};
    return {'lat': p.lat.toStringAsFixed(3), 'lng': p.lng.toStringAsFixed(3)};
  }

  /// Ask once per launch (the system dialog only shows the first time).
  static Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever ||
          perm == LocationPermission.unableToDetermine) {
        return;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) point.value = (lat: last.latitude, lng: last.longitude);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)),
      );
      final old = point.value;
      // Only re-rank when the phone actually moved (~>2 km).
      if (old == null ||
          Geolocator.distanceBetween(
                  old.lat, old.lng, pos.latitude, pos.longitude) >
              2000) {
        point.value = (lat: pos.latitude, lng: pos.longitude);
      }
    } catch (_) {
      // No GPS / timeout → the server falls back to the IP location.
    }
  }
}

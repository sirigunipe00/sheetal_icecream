import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Road distance + ETA + polyline between two points.
///
/// Priority:
/// 1. Google Directions API when `GOOGLE_MAPS_API_KEY` is set in `.env`
///    (matches Google Maps Navigate closely, traffic-aware with `departure_time=now`)
/// 2. Free public OSRM routing (no API key) — road distance/time without traffic
class RouteResult {
  const RouteResult({
    required this.distanceMeters,
    required this.durationSeconds,
    required this.points,
    this.provider = 'osrm',
  });

  final double distanceMeters;
  final int durationSeconds;
  final List<LatLng> points;
  final String provider;

  int get durationMinutes {
    final mins = (durationSeconds / 60).ceil();
    return mins < 1 ? 1 : mins;
  }

  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters.round()} m';
    final km = distanceMeters / 1000;
    return '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
  }
}

class RouteService {
  const RouteService._();

  static String? get _googleKey {
    try {
      final key = dotenv.env['GOOGLE_MAPS_API_KEY']?.trim();
      if (key == null || key.isEmpty) return null;
      return key;
    } catch (_) {
      return null;
    }
  }

  /// Fetches a driving route from [from] → [to].
  static Future<RouteResult?> fetchDrivingRoute({
    required LatLng from,
    required LatLng to,
  }) async {
    final key = _googleKey;
    if (key != null) {
      final google = await _googleDirections(from: from, to: to, apiKey: key);
      if (google != null) return google;
    }
    return _osrmDriving(from: from, to: to);
  }

  static Future<RouteResult?> _osrmDriving({
    required LatLng from,
    required LatLng to,
  }) async {
    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson',
    );
    try {
      final res = await http.get(url).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['code']?.toString() != 'Ok') return null;
      final routes = json['routes'];
      if (routes is! List || routes.isEmpty) return null;
      final route = routes.first as Map<String, dynamic>;
      final distance = (route['distance'] as num?)?.toDouble() ?? 0;
      final duration = (route['duration'] as num?)?.round() ?? 0;
      final geometry = route['geometry'];
      final coords = geometry is Map ? geometry['coordinates'] : null;
      final points = <LatLng>[];
      if (coords is List) {
        for (final c in coords) {
          if (c is List && c.length >= 2) {
            points.add(
              LatLng(
                (c[1] as num).toDouble(),
                (c[0] as num).toDouble(),
              ),
            );
          }
        }
      }
      if (points.isEmpty) {
        points.addAll([from, to]);
      }
      return RouteResult(
        distanceMeters: distance,
        durationSeconds: duration,
        points: points,
        provider: 'osrm',
      );
    } catch (e) {
      debugPrint('[RouteService] OSRM failed: $e');
      return null;
    }
  }

  static Future<RouteResult?> _googleDirections({
    required LatLng from,
    required LatLng to,
    required String apiKey,
  }) async {
    final url = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
      'origin': '${from.latitude},${from.longitude}',
      'destination': '${to.latitude},${to.longitude}',
      'mode': 'driving',
      'departure_time': 'now',
      'key': apiKey,
    });
    try {
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['status']?.toString() != 'OK') {
        debugPrint('[RouteService] Google status: ${json['status']}');
        return null;
      }
      final routes = json['routes'];
      if (routes is! List || routes.isEmpty) return null;
      final route = routes.first as Map<String, dynamic>;
      final legs = route['legs'];
      if (legs is! List || legs.isEmpty) return null;
      final leg = legs.first as Map<String, dynamic>;
      final distance =
          (leg['distance'] is Map ? (leg['distance']['value'] as num?) : null)
                  ?.toDouble() ??
              0;
      // Prefer traffic-aware duration when present.
      final durationValue =
          (leg['duration_in_traffic'] is Map
                  ? (leg['duration_in_traffic']['value'] as num?)
                  : null) ??
              (leg['duration'] is Map
                  ? (leg['duration']['value'] as num?)
                  : null) ??
              0;
      final overview = route['overview_polyline'];
      final encoded =
          overview is Map ? overview['points']?.toString() : null;
      final points = encoded == null || encoded.isEmpty
          ? <LatLng>[from, to]
          : _decodePolyline(encoded);
      return RouteResult(
        distanceMeters: distance,
        durationSeconds: durationValue.round(),
        points: points,
        provider: 'google',
      );
    } catch (e) {
      debugPrint('[RouteService] Google Directions failed: $e');
      return null;
    }
  }

  /// Decodes an encoded Google polyline string into LatLng points.
  static List<LatLng> _decodePolyline(String encoded) {
    final points = <LatLng>[];
    var index = 0;
    var lat = 0;
    var lng = 0;
    while (index < encoded.length) {
      var shift = 0;
      var result = 0;
      int b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return points;
  }
}

import 'dart:math' as math;
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

class DeviceLocationDetails {
  const DeviceLocationDetails({
    this.street,
    this.locality,
    this.subLocality,
    this.city,
    this.state,
    this.postalCode,
    this.landmark,
    this.latitude,
    this.longitude,
    required this.preview,
  });

  final String? street;
  final String? locality;
  final String? subLocality;
  final String? city;
  final String? state;
  final String? postalCode;
  final String? landmark;
  final double? latitude;
  final double? longitude;
  final String preview;
}

class DeviceCoordinatesResult {
  const DeviceCoordinatesResult({
    this.latitude,
    this.longitude,
    this.errorMessage,
    this.permissionDeniedForever = false,
    this.serviceDisabled = false,
  });

  final double? latitude;
  final double? longitude;
  final String? errorMessage;
  final bool permissionDeniedForever;
  final bool serviceDisabled;

  bool get hasCoordinates => latitude != null && longitude != null;
}

class DeviceLocation {
  const DeviceLocation._();

  static Future<DeviceCoordinatesResult>? _inflightCoords;

  /// Haversine distance in kilometers between two lat/lng points.
  static double distanceKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  /// Resolves current GPS coordinates with graceful permission & error handling.
  /// Serializes concurrent calls so Android/iOS permission prompts never clash.
  static Future<DeviceCoordinatesResult> resolveCoordinates({
    bool requestPermission = true,
  }) {
    final existing = _inflightCoords;
    if (existing != null) return existing;

    final future = _resolveCoordinatesImpl(
      requestPermission: requestPermission,
    ).whenComplete(() {
      _inflightCoords = null;
    });
    _inflightCoords = future;
    return future;
  }

  static Future<DeviceCoordinatesResult> _resolveCoordinatesImpl({
    required bool requestPermission,
  }) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        return const DeviceCoordinatesResult(
          errorMessage: 'Location services are turned off',
          serviceDisabled: true,
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return const DeviceCoordinatesResult(
          errorMessage: 'Location permission denied',
        );
      }
      if (permission == LocationPermission.deniedForever) {
        return const DeviceCoordinatesResult(
          errorMessage: 'Location permission blocked in Settings',
          permissionDeniedForever: true,
        );
      }

      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 8),
          ),
        );
        return DeviceCoordinatesResult(
          latitude: position.latitude,
          longitude: position.longitude,
        );
      } catch (_) {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          return DeviceCoordinatesResult(
            latitude: last.latitude,
            longitude: last.longitude,
          );
        }
        return const DeviceCoordinatesResult(
          errorMessage: 'Could not determine current location',
        );
      }
    } catch (_) {
      return const DeviceCoordinatesResult(
        errorMessage: 'Location unavailable',
      );
    }
  }

  static Future<void> openSettings({bool locationSettings = false}) async {
    try {
      if (locationSettings) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }

  /// Geocodes a saved address string to coordinates for nearest-store matching.
  /// Returns null gracefully if geocoding fails or times out.
  static Future<({double lat, double lng})?> geocodeAddress(
    String address,
  ) async {
    final q = address.trim();
    if (q.isEmpty) return null;
    try {
      final places = await Geocoding()
          .locationFromAddress(q)
          .timeout(const Duration(seconds: 6));
      if (places.isEmpty) return null;
      return (lat: places.first.latitude, lng: places.first.longitude);
    } catch (_) {
      return null;
    }
  }

  /// Last known GPS, used when an order is placed so the partner app can map it.
  /// Does not prompt for permission.
  static Future<({double lat, double lng})?> quickCoordinates() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) {
        return (lat: last.latitude, lng: last.longitude);
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 4),
        ),
      );
      return (lat: position.latitude, lng: position.longitude);
    } catch (_) {
      return null;
    }
  }

  static Future<String> currentLabel() async {
    try {
      final details = await currentDetails();
      return 'Delivering to ${details.preview}';
    } on DeviceLocationException catch (e) {
      return e.message;
    }
  }

  /// Resolves GPS → placemark fields for address autofill (Blinkit-style).
  static Future<DeviceLocationDetails> currentDetails() async {
    final resolved = await resolveCoordinates(requestPermission: true);
    if (!resolved.hasCoordinates) {
      throw DeviceLocationException(
        resolved.errorMessage ?? 'Location unavailable',
      );
    }

    final lat = resolved.latitude!;
    final lng = resolved.longitude!;

    try {
      final marks = await Geocoding().placemarkFromCoordinates(lat, lng);
      if (marks.isEmpty) {
        return DeviceLocationDetails(
          latitude: lat,
          longitude: lng,
          preview: '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}',
        );
      }

      final place = marks.first;
      final street = _firstNonEmpty([
        place.thoroughfare,
        place.street,
        place.name,
      ]);
      final subLocality = _firstNonEmpty([place.subLocality]);
      final locality = _firstNonEmpty([
        place.subLocality,
        place.locality,
      ]);
      final city = _firstNonEmpty([
        place.locality,
        place.subAdministrativeArea,
      ]);
      final state = _firstNonEmpty([place.administrativeArea]);
      final postal = _firstNonEmpty([place.postalCode]);
      final landmark = _firstNonEmpty([
        place.name,
        place.thoroughfare,
      ]);

      final area = _firstNonEmpty([subLocality, locality, city]);
      final previewCity = _firstNonEmpty([city, state]);
      final preview = (area != null &&
              previewCity != null &&
              area.toLowerCase() != previewCity.toLowerCase())
          ? '$area, $previewCity'
          : (area ?? previewCity ?? 'Current location');

      return DeviceLocationDetails(
        street: street,
        locality: locality,
        subLocality: subLocality,
        city: city,
        state: state,
        postalCode: postal,
        landmark: landmark,
        latitude: lat,
        longitude: lng,
        preview: preview,
      );
    } catch (_) {
      return DeviceLocationDetails(
        latitude: lat,
        longitude: lng,
        preview: '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}',
      );
    }
  }

  static String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      final text = value?.trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }
}

class DeviceLocationException implements Exception {
  const DeviceLocationException(this.message);
  final String message;

  @override
  String toString() => message;
}

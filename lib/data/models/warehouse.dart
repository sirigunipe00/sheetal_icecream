import 'package:equatable/equatable.dart';

class Warehouse extends Equatable {
  const Warehouse({
    required this.id,
    required this.code,
    required this.name,
    required this.address,
    this.phone = '+91 73000 51000',
    this.email,
    this.city = 'Hyderabad',
    this.pincode,
    this.latitude,
    this.longitude,
    this.serviceRadiusKm = 12,
    this.gstin,
    this.isActive = true,
    this.isCentral = false,
  });

  final String id;
  final String code;
  final String name;
  final String address;
  final String phone;
  final String? email;
  final String city;
  final String? pincode;
  final double? latitude;
  final double? longitude;
  final double serviceRadiusKm;
  final String? gstin;
  final bool isActive;
  final bool isCentral;

  factory Warehouse.fromMap(Map<String, dynamic> map) {
    return Warehouse(
      id: map['id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Store',
      address: map['address']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '+91 73000 51000',
      email: map['email']?.toString(),
      city: map['city']?.toString() ?? 'Hyderabad',
      pincode: map['pincode']?.toString(),
      latitude: _asDouble(map['latitude']),
      longitude: _asDouble(map['longitude']),
      serviceRadiusKm: _asDouble(map['service_radius_km']) ?? 12,
      gstin: map['gstin']?.toString(),
      isActive: map['is_active'] == true,
      isCentral: map['is_central'] == true,
    );
  }

  Map<String, dynamic> toWriteMap() {
    return {
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
      'address': address.trim(),
      'phone': phone.trim(),
      'email': (email == null || email!.trim().isEmpty) ? null : email!.trim(),
      'city': city.trim().isEmpty ? 'Hyderabad' : city.trim(),
      'pincode':
          (pincode == null || pincode!.trim().isEmpty) ? null : pincode!.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'service_radius_km': serviceRadiusKm,
      'gstin': (gstin == null || gstin!.trim().isEmpty) ? null : gstin!.trim(),
      'is_active': isActive,
      'is_central': isCentral,
    };
  }

  static double? _asDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  @override
  List<Object?> get props => [
        id,
        code,
        name,
        address,
        phone,
        email,
        city,
        pincode,
        latitude,
        longitude,
        serviceRadiusKm,
        gstin,
        isActive,
        isCentral,
      ];
}

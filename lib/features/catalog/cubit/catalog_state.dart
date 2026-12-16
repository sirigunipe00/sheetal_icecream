import 'package:equatable/equatable.dart';
import 'package:sheetal_icecream/core/delivery/delivery_pricing.dart';
import 'package:sheetal_icecream/data/catalog/catalog_repository.dart';
import 'package:sheetal_icecream/data/models/product.dart';
import 'package:sheetal_icecream/data/models/user_address.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';

class CatalogState extends Equatable {
  const CatalogState({
    required this.products,
    required this.categories,
    this.segments = const [],
    this.categoryImages = const {},
    this.category = 'All',
    this.query = '',
    this.wishlist = const {},
    this.sortBy = 'rel',
    this.selectedSegment = 'Ice Cream Menu',
    this.openedCategory,
    this.loading = false,
    this.error,
    this.loadStartedAt,
    this.lastLoadMs,
    this.stores = const [],
    this.selectedStore,
    this.nearestStoreId,
    this.storeDistancesKm = const {},
    this.deliveryDrivingKm,
    this.storesLoading = false,
    this.locationNote,
    this.locationDeniedForever = false,
    this.locationServiceDisabled = false,
    this.selectedAddress,
    this.deliveryLocationLabel = 'Finding your location…',
    this.locationServiceable = true,
  });

  final List<Product> products;
  final List<String> categories;
  final List<CategorySegment> segments;
  final Map<String, String> categoryImages;
  final String category;
  final String query;
  final Set<int> wishlist;
  final String sortBy;
  final String selectedSegment;

  /// Category listing opened from the Categories tab. Null stays on the grid.
  final String? openedCategory;
  final bool loading;
  final String? error;

  /// When the current Supabase catalog fetch started (for live timer UI).
  final DateTime? loadStartedAt;

  /// Last completed catalog fetch duration in milliseconds.
  final int? lastLoadMs;

  /// Active stores (warehouses) available for customer selection.
  final List<Warehouse> stores;

  /// Currently selected store whose inventory is displayed across the app.
  final Warehouse? selectedStore;

  /// ID of the nearest detected store (when device location is available).
  final String? nearestStoreId;

  /// Map of warehouseId -> distance in km from user's location (straight-line).
  final Map<String, double> storeDistancesKm;

  /// Driving distance (km) from selected store → current delivery pin, when known.
  final double? deliveryDrivingKm;

  /// True while fetching stores or switching stores.
  final bool storesLoading;

  /// Graceful status note when location permission/access was unavailable.
  final String? locationNote;
  final bool locationDeniedForever;
  final bool locationServiceDisabled;

  /// Currently selected saved delivery address (default address after login, or user-chosen).
  final UserAddress? selectedAddress;

  /// Label displayed in Home header ("Delivering to ...").
  final String deliveryLocationLabel;

  /// False when the user's current/selected delivery location is outside all
  /// active stores' service_radius_km (shows "Store is coming soon").
  final bool locationServiceable;

  /// True when at least one active warehouse exists in the backend.
  bool get hasActiveStores => stores.isNotEmpty;

  /// Customer can browse & checkout only with an active selected store.
  bool get canShop =>
      hasActiveStores && selectedStore != null && locationServiceable;

  /// Preferred distance for fee / radius checks: driving when available.
  double? get deliveryDistanceKm {
    if (deliveryDrivingKm != null) return deliveryDrivingKm;
    final id = selectedStore?.id;
    if (id == null) return null;
    return storeDistancesKm[id];
  }

  /// True when selected store → pin is within the 5 km delivery cap.
  bool get isWithinDeliveryRadius {
    final store = selectedStore;
    if (store == null) return false;
    return DeliveryPricing.isWithinRadius(
      deliveryDistanceKm,
      storeRadiusKm: store.serviceRadiusKm,
    );
  }

  /// Distinct cities where active stores currently operate.
  List<String> get serviceableCities {
    final seen = <String>{};
    final result = <String>[];
    for (final s in stores) {
      final c = s.city.trim();
      if (c.isNotEmpty && seen.add(c.toLowerCase())) {
        result.add(c);
      }
    }
    return result;
  }

  bool isWishlisted(int id) => wishlist.contains(id);

  double? distanceForStore(String storeId) => storeDistancesKm[storeId];

  List<Product> get visible {
    var list = [
      for (final product in products)
        if ((category == 'All' || product.category == category) &&
            (query.isEmpty || product.name.toLowerCase().contains(query)))
          product,
    ];
    if (sortBy == 'lo') {
      list.sort((a, b) => a.price.compareTo(b.price));
    } else if (sortBy == 'hi') {
      list.sort((a, b) => b.price.compareTo(a.price));
    }
    return list;
  }

  List<Product> get wishlistedProducts {
    return products.where((p) => wishlist.contains(p.id)).toList();
  }

  List<Product> get bestSellers {
    final ranked = products.where((product) => product.bestSellerRank != null).toList()
      ..sort((a, b) => a.bestSellerRank!.compareTo(b.bestSellerRank!));
    return ranked;
  }

  List<Product> get newArrivals => products.where((p) => p.isNew).toList();

  CatalogState copyWith({
    List<Product>? products,
    List<String>? categories,
    List<CategorySegment>? segments,
    Map<String, String>? categoryImages,
    String? category,
    String? query,
    Set<int>? wishlist,
    String? sortBy,
    String? selectedSegment,
    String? openedCategory,
    bool clearOpenedCategory = false,
    bool? loading,
    Object? error = _keepError,
    DateTime? loadStartedAt,
    bool clearLoadStartedAt = false,
    int? lastLoadMs,
    List<Warehouse>? stores,
    Object? selectedStore = _keepValue,
    Object? nearestStoreId = _keepValue,
    Map<String, double>? storeDistancesKm,
    Object? deliveryDrivingKm = _keepValue,
    bool clearDeliveryDrivingKm = false,
    bool? storesLoading,
    Object? locationNote = _keepValue,
    bool? locationDeniedForever,
    bool? locationServiceDisabled,
    Object? selectedAddress = _keepValue,
    String? deliveryLocationLabel,
    bool? locationServiceable,
  }) {
    return CatalogState(
      products: products ?? this.products,
      categories: categories ?? this.categories,
      segments: segments ?? this.segments,
      categoryImages: categoryImages ?? this.categoryImages,
      category: category ?? this.category,
      query: query ?? this.query,
      wishlist: wishlist ?? this.wishlist,
      sortBy: sortBy ?? this.sortBy,
      selectedSegment: selectedSegment ?? this.selectedSegment,
      openedCategory:
          clearOpenedCategory ? null : (openedCategory ?? this.openedCategory),
      loading: loading ?? this.loading,
      error: identical(error, _keepError) ? this.error : error as String?,
      loadStartedAt: clearLoadStartedAt
          ? null
          : (loadStartedAt ?? this.loadStartedAt),
      lastLoadMs: lastLoadMs ?? this.lastLoadMs,
      stores: stores ?? this.stores,
      selectedStore: identical(selectedStore, _keepValue)
          ? this.selectedStore
          : selectedStore as Warehouse?,
      nearestStoreId: identical(nearestStoreId, _keepValue)
          ? this.nearestStoreId
          : nearestStoreId as String?,
      storeDistancesKm: storeDistancesKm ?? this.storeDistancesKm,
      deliveryDrivingKm: clearDeliveryDrivingKm
          ? null
          : (identical(deliveryDrivingKm, _keepValue)
              ? this.deliveryDrivingKm
              : deliveryDrivingKm as double?),
      storesLoading: storesLoading ?? this.storesLoading,
      locationNote: identical(locationNote, _keepValue)
          ? this.locationNote
          : locationNote as String?,
      locationDeniedForever:
          locationDeniedForever ?? this.locationDeniedForever,
      locationServiceDisabled:
          locationServiceDisabled ?? this.locationServiceDisabled,
      selectedAddress: identical(selectedAddress, _keepValue)
          ? this.selectedAddress
          : selectedAddress as UserAddress?,
      deliveryLocationLabel:
          deliveryLocationLabel ?? this.deliveryLocationLabel,
      locationServiceable: locationServiceable ?? this.locationServiceable,
    );
  }

  static const Object _keepError = Object();
  static const Object _keepValue = Object();

  @override
  List<Object?> get props => [
        products,
        categories,
        segments,
        categoryImages,
        category,
        query,
        wishlist,
        sortBy,
        selectedSegment,
        openedCategory,
        loading,
        error,
        loadStartedAt,
        lastLoadMs,
        stores,
        selectedStore,
        nearestStoreId,
        storeDistancesKm,
        deliveryDrivingKm,
        storesLoading,
        locationNote,
        locationDeniedForever,
        locationServiceDisabled,
        selectedAddress,
        deliveryLocationLabel,
        locationServiceable,
      ];
}

import 'package:equatable/equatable.dart';
import 'package:sheetal_icecream/data/catalog/catalog_repository.dart';
import 'package:sheetal_icecream/data/models/product.dart';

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

  bool isWishlisted(int id) => wishlist.contains(id);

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
    );
  }

  static const Object _keepError = Object();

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
      ];
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_cubit.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_cubit.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_state.dart';
import 'package:sheetal_icecream/services/device_location.dart';

class StoreSelectorSheet extends StatefulWidget {
  const StoreSelectorSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MultiBlocProvider(
        providers: [
          BlocProvider.value(value: context.read<CatalogCubit>()),
          BlocProvider.value(value: context.read<CartCubit>()),
        ],
        child: const StoreSelectorSheet(),
      ),
    );
  }

  @override
  State<StoreSelectorSheet> createState() => _StoreSelectorSheetState();
}

class _StoreSelectorSheetState extends State<StoreSelectorSheet> {
  bool _detectingNearest = false;

  @override
  void initState() {
    super.initState();
    // Refresh store list quietly so newly added stores appear without overriding selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<CatalogCubit>().refreshStores();
      }
    });
  }

  Future<void> _useNearestStore() async {
    setState(() => _detectingNearest = true);
    await context.read<CatalogCubit>().detectNearestStore();
    if (!mounted) return;
    setState(() => _detectingNearest = false);
    final state = context.read<CatalogCubit>().state;
    if (state.nearestStoreId != null && state.selectedStore != null) {
      Navigator.of(context).pop();
    }
  }

  String _formatDistance(double km) {
    if (km < 1) {
      return '${(km * 1000).round()} m away';
    }
    return '${km.toStringAsFixed(1)} km away';
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.78;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: BlocBuilder<CatalogCubit, CatalogState>(
          builder: (context, state) {
            final stores = state.stores;
            final selectedId = state.selectedStore?.id;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.linePink,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.storefront_rounded,
                          color: AppColors.primary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Select Store',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.royalPurple,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Products shown match your selected store inventory',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.softMuted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppColors.softMuted,
                        ),
                      ),
                    ],
                  ),
                ),

                // Use Nearest Store action + graceful location note
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _detectingNearest ? null : _useNearestStore,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.linePink),
                          backgroundColor: const Color(0xFFFFF6FA),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: _detectingNearest
                            ? const IceCreamLoader.small(size: 18)
                            : const Icon(Icons.my_location_rounded, size: 18),
                        label: Text(
                          _detectingNearest
                              ? 'Detecting nearest store…'
                              : 'Use Nearest Store (Current Location)',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (state.locationNote != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFFED7AA),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.location_off_rounded,
                                size: 16,
                                color: Color(0xFFC2410C),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  state.locationNote!,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF9A3412),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (state.locationDeniedForever ||
                                  state.locationServiceDisabled)
                                TextButton(
                                  onPressed: () => DeviceLocation.openSettings(
                                    locationSettings:
                                        state.locationServiceDisabled,
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Settings',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const Divider(height: 1, color: AppColors.linePink),

                // Store list
                if (state.storesLoading && stores.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: IceCreamLoader(label: 'Finding stores…'),
                    ),
                  )
                else if (stores.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                    child: Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.storefront_rounded,
                            size: 36,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'No store is currently available.\nPlease try again sometime.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.35,
                            fontWeight: FontWeight.w800,
                            color: AppColors.royalPurple,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () =>
                              context.read<CatalogCubit>().refreshStores(),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                      itemCount: stores.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final store = stores[index];
                        final isSelected = store.id == selectedId;
                        final isNearest = store.id == state.nearestStoreId;
                        final dist = state.distanceForStore(store.id);

                        return _StoreTile(
                          store: store,
                          isSelected: isSelected,
                          isNearest: isNearest,
                          distanceLabel:
                              dist != null ? _formatDistance(dist) : null,
                          onTap: () async {
                            final catalogCubit = context.read<CatalogCubit>();
                            final cartCubit = context.read<CartCubit>();
                            final messenger = ScaffoldMessenger.of(context);
                            final prevKeys = {
                              for (final l in cartCubit.state.lines)
                                (l.product.id, l.variantId),
                            };
                            Navigator.of(context).pop();
                            await catalogCubit.selectStore(store);
                            cartCubit.reconcileWithCatalog();
                            final afterKeys = {
                              for (final l in cartCubit.state.lines)
                                (l.product.id, l.variantId),
                            };
                            final removed =
                                prevKeys.difference(afterKeys).length;
                            if (removed > 0) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Removed $removed item${removed == 1 ? '' : 's'} out of stock at ${store.name}.',
                                  ),
                                  backgroundColor: AppColors.deepInk,
                                  duration: const Duration(seconds: 3),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({
    required this.store,
    required this.isSelected,
    required this.isNearest,
    required this.distanceLabel,
    required this.onTap,
  });

  final Warehouse store;
  final bool isSelected;
  final bool isNearest;
  final String? distanceLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? const Color(0xFFFFF2F8) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.linePink,
              width: isSelected ? 1.6 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.storefront_rounded,
                  size: 18,
                  color: isSelected ? Colors.white : AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            store.name,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.deepInk,
                            ),
                          ),
                        ),
                        if (isNearest)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Nearest',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (store.address.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        store.city.isNotEmpty &&
                                !store.address
                                    .toLowerCase()
                                    .contains(store.city.toLowerCase())
                            ? '${store.address}, ${store.city}'
                            : store.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.softMuted,
                          height: 1.3,
                        ),
                      ),
                    ],
                    if (distanceLabel != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const Icon(
                            Icons.near_me_rounded,
                            size: 12,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            distanceLabel!,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.royalPurple,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: isSelected ? AppColors.primary : AppColors.linePink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

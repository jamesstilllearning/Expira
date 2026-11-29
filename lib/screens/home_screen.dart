import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/errors/failure.dart';
import '../core/utils/date_utils.dart' as app_date_utils;
import '../controllers/inventory_controller.dart';
import '../domain/models/app_settings.dart';
import '../domain/models/consumption_record.dart';
import '../domain/models/expiry_status.dart';
import '../domain/models/food_item.dart';
import '../domain/models/storage_location.dart';
import '../models/food_item.dart' as legacy_food_item;
import '../models/storage_location.dart' as legacy_storage_location;
import '../models/impact_stats.dart';
import '../services/item_storage.dart';
import '../presentation/providers/state_providers.dart';
import '../presentation/providers/usecase_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_loading_indicator.dart';
import '../widgets/app_card.dart';
import '../widgets/impact_panel.dart';
import '../widgets/daily_companion.dart';
import '../widgets/sky_backdrop.dart';
import '../widgets/inventory_health_card.dart';
import '../widgets/section_header.dart';
import 'item_form_screen.dart';
import 'item_detail_screen.dart';

/// Home screen using Riverpod for state management and go_router for navigation.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.controller,
    this.onOpenInventory,
    this.onOpenSettings,
    this.onScanBarcode,
    this.onOpenCalendar,
    this.onOpenNotifications,
  });

  final InventoryController? controller;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onScanBarcode;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenNotifications;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final InventoryController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? InventoryController(ItemStorage());
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch the food items stream from the repository
    final itemsAsync = ref.watch(foodItemsStreamProvider);
    final settingsAsync = ref.watch(appSettingsStreamProvider);

    return Scaffold(
      body: itemsAsync.when(
        loading: () => const AppLoadingIndicator(
          showText: true,
          text: 'Loading your inventory...',
        ),
        error: (error, stack) => _ErrorState(
          message: 'Failed to load inventory',
          onRetry: () => ref.invalidate(foodItemsStreamProvider),
        ),
        data: (result) {
          final items = result.getOrElse(<FoodItem>[]);
          // Get settings for thresholds
          final thresholds = settingsAsync.whenOrNull(
                data: (s) => s.getOrElse(const AppSettings()).thresholds,
              ) ??
              ExpiryThresholds.strict;

          // Compute prioritized items (sorted by days left)
          final prioritized = [...items]
            ..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));

          // Compute all statistics
          final stats = _computeStats(items, thresholds);
          final categoryStats = _getCategoryStats(items);
          final consumptionRecordsAsync = ref.watch(consumptionRecordsStreamProvider);

          return ListView(
            padding: EdgeInsets.zero,
            children: [
              _SkyHeader(
                dailyMessage: app_date_utils.dailyMessageFor(DateTime.now()),
                onOpenSettings: widget.onOpenSettings,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  20,
                  AppSpacing.lg,
                  20,
                  32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Hero Card - Most urgent item
                    _HeroCard(
                      item: prioritized.isEmpty ? null : prioritized.first,
                      onMarkUsed: (id) => _markItemUsed(context, ref, id),
                      onViewDetail: (item) => _openItemDetail(context, item),
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    // Inventory Health Card
                    SectionHeader(
                      title: 'Inventory Health',
                      action: TextButton(
                        onPressed: widget.onOpenInventory ??
                            () => context.go('/inventory'),
                        child: const Text('View all'),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    InventoryHealthCard(
                      onTap: widget.onOpenInventory ??
                          () => context.go('/inventory'),
                      expiring: stats.expiredItems + stats.expiringSoonItems,
                      soon: stats.expiringSoonItems,
                      safe: stats.safeItems,
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    // Category Breakdown
                    if (categoryStats.isNotEmpty) ...[
                      const SectionHeader(title: 'Categories'),
                      const SizedBox(height: AppSpacing.md),
                      _CategoryBreakdown(
                        categoryStats: categoryStats,
                        totalItems: stats.totalItems,
                      ),
                      const SizedBox(height: AppSpacing.xl),
                    ],

                    // Impact Panel
                    const SectionHeader(title: 'Your Impact'),
                    const SizedBox(height: AppSpacing.md),
                    consumptionRecordsAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                      data: (records) => ImpactPanel(
                        stats: ImpactStats.fromRecords(
                          records.getOrElse(<ConsumptionRecord>[]),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => ItemFormScreen.open(context, _controller),
        tooltip: 'Add item',
        child: const Icon(Icons.add),
      ),
    );
  }

  // Helper methods
  Future<void> _markItemUsed(BuildContext context, WidgetRef ref, String id) async {
    final result = await ref.read(markFoodItemUsedUseCaseProvider)(id, usedBy: '');
    if (result is FailureResult<void> && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to mark item as used: ${result.failure.userMessage}')),
      );
    }
  }

  void _openItemDetail(BuildContext context, FoodItem item) {
    ItemDetailScreen.open(
      context,
      _controller,
      _toLegacyFoodItem(item),
    );
  }

  legacy_food_item.FoodItem _toLegacyFoodItem(FoodItem item) {
    return legacy_food_item.FoodItem(
      id: item.id,
      name: item.name,
      category: item.category,
      expiryDate: item.expiryDate,
      quantity: item.quantity,
      barcode: item.barcode,
      location: _toLegacyLocation(item.location),
      productId: item.productId,
      brand: item.brand,
      purchaseDate: item.purchaseDate,
      imageUrl: item.imageUrl,
      notes: item.notes,
    );
  }

  legacy_storage_location.StorageLocation? _toLegacyLocation(
    StorageLocation location,
  ) {
    return switch (location) {
      Fridge() => legacy_storage_location.StorageLocation.fridge,
      Freezer() => legacy_storage_location.StorageLocation.freezer,
      Pantry() => legacy_storage_location.StorageLocation.pantry,
      Bathroom() => legacy_storage_location.StorageLocation.bathroom,
      BeautyProducts() => legacy_storage_location.StorageLocation.beautyProducts,
      Other() => legacy_storage_location.StorageLocation.other,
      _ => legacy_storage_location.StorageLocation.other,
    };
  }

  _DashboardStats _computeStats(
    List<FoodItem> items,
    ExpiryThresholds thresholds,
  ) {
    int safe = 0;
    int expiringSoon = 0;
    int expired = 0;

    for (final item in items) {
      final status = _classifyItem(item, thresholds);
      switch (status) {
        case Safe():
          safe++;
          break;
        case Soon():
        case Expiring():
          expiringSoon++;
          break;
        case Expired():
          expired++;
          break;
      }
    }

    return _DashboardStats(
      totalItems: items.length,
      safeItems: safe,
      expiringSoonItems: expiringSoon,
      expiredItems: expired,
    );
  }

  ExpiryStatus _classifyItem(FoodItem item, ExpiryThresholds thresholds) {
    final days = item.daysLeft;
    if (days < 0) return const ExpiryStatus.expired();
    if (days <= thresholds.expiringDays) return const ExpiryStatus.expiring();
    if (days <= thresholds.soonDays) return const ExpiryStatus.soon();
    return const ExpiryStatus.safe();
  }

  Map<String, int> _getCategoryStats(List<FoodItem> items) {
    final stats = <String, int>{};
    for (final item in items) {
      stats[item.category] = (stats[item.category] ?? 0) + item.quantity;
    }
    // Sort by count descending
    final sortedEntries = stats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sortedEntries.take(6));
  }
}

/// Error state widget
class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 64,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Data class for dashboard statistics
class _DashboardStats {
  const _DashboardStats({
    required this.totalItems,
    required this.safeItems,
    required this.expiringSoonItems,
    required this.expiredItems,
  });

  final int totalItems;
  final int safeItems;
  final int expiringSoonItems;
  final int expiredItems;
}

/// Sky header with greeting, app title, settings, and daily companion
class _SkyHeader extends ConsumerWidget {
  const _SkyHeader({
    required this.dailyMessage,
    this.onOpenSettings,
  });

  final String dailyMessage;
  final VoidCallback? onOpenSettings;

  static const _textShadow = [
    Shadow(color: Color(0x66000000), blurRadius: 12)
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
            ? 'Good afternoon'
            : 'Good evening';

    return SkyBackdrop(
      height: topInset + 210,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, topInset + 12, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        greeting,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                          shadows: _textShadow,
                        ),
                      ),
                      Text(
                        'ExPIRA',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          shadows: _textShadow,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Settings',
                  onPressed: onOpenSettings ?? () => context.go('/settings'),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color.fromARGB(255, 0, 0, 0)
                        .withValues(alpha: 0.2),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DailyCompanion(message: dailyMessage),
          ],
        ),
      ),
    );
  }
}

/// Hero card showing the most urgent item
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.item,
    required this.onMarkUsed,
    required this.onViewDetail,
  });

  final FoodItem? item;
  final Function(String) onMarkUsed;
  final Function(FoodItem) onViewDetail;

  @override
  Widget build(BuildContext context) {
    final next = item;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.brandDeep,
        borderRadius: BorderRadius.circular(28),
      ),
      child: next == null ? _emptyContent(context) : _content(context, next),
    );
  }

  Widget _emptyContent(BuildContext context) {
    return _EmptyState(
      icon: Icons.eco_outlined,
      message:
          'Nothing tracked yet\nAdd your first item and ExPIRA will tell you what to use first.',
      action: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.brandDeep,
          minimumSize: const Size(48, 48),
        ),
        onPressed: () => ItemFormScreen.open(context, _controllerForEmpty),
        child: const Text('Add first item'),
      ),
    );
  }

  // The empty-state "Add first item" button is rendered inside a StatelessWidget
  // that has no controller. Fall back to opening the form via the router's owned
  // controller is not possible here; use a throwaway controller.
  InventoryController get _controllerForEmpty =>
      InventoryController(ItemStorage());

  Widget _content(BuildContext context, FoodItem next) {
    final theme = Theme.of(context);
    final days = next.daysLeft;
    final fraction = days < 0 ? 0.0 : (days.clamp(0, 30) / 30).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'USE FIRST',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white70,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    next.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    app_date_utils.describeDaysLeft(days),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: Colors.white70),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            _DaysRing(days: days, fraction: fraction),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.brandDeep,
                ),
                onPressed: () => onMarkUsed(next.id),
                child: const Text('Mark as used'),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              onPressed: () => onViewDetail(next),
              child: const Text('View Item'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Animated days ring for the hero card
class _DaysRing extends StatefulWidget {
  const _DaysRing({required this.days, required this.fraction});

  final int days;
  final double fraction;

  @override
  State<_DaysRing> createState() => _DaysRingState();
}

class _DaysRingState extends State<_DaysRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    if (widget.days < 0) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _DaysRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.days < 0 && oldWidget.days >= 0) {
      _pulseController.repeat(reverse: true);
    } else if (widget.days >= 0 && oldWidget.days < 0) {
      _pulseController.stop();
      _pulseController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isExpired = widget.days < 0;

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, _) {
        final pulseScale = isExpired
            ? 1.0 + 0.08 * _pulseController.value
            : 1.0;
        return Transform.scale(
          scale: pulseScale,
          child: SizedBox(
            width: 84,
            height: 84,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: isExpired ? 1.0 : widget.fraction,
                  strokeWidth: 7,
                  backgroundColor: Colors.white24,
                  color: Colors.white,
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isExpired ? '!' : '${widget.days}',
                      style: theme.textTheme.headlineSmall
                          ?.copyWith(color: Colors.white),
                    ),
                    Text(
                      isExpired ? 'overdue' : 'days',
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: Colors.white70),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Category breakdown visualization
class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({
    required this.categoryStats,
    required this.totalItems,
  });

  final Map<String, int> categoryStats;
  final int totalItems;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = categoryStats.entries.toList();

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'By Category',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$totalItems items',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          ...entries.asMap().entries.map((entry) {
            final index = entry.key;
            final categoryEntry = entry.value;
            final percentage =
                (categoryEntry.value / totalItems).clamp(0.0, 1.0);
            final colors = [
              AppColors.brand,
              AppColors.soon,
              AppColors.safe,
              AppColors.expiring,
              AppColors.deep,
              AppColors.accent,
            ];
            final color = colors[index % colors.length];

            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        categoryEntry.key,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        '${categoryEntry.value} items (${(percentage * 100).round()}%)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: LinearProgressIndicator(
                      value: percentage,
                      minHeight: 8,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation(color),
                    ),
                  ),
                ],
              )
          );
          }),
        ],
      ),
    );
  }
}

/// Local empty state widget to avoid conflict with widgets/empty_state.dart
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: AppSpacing.md),
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (action != null) ...[
          const SizedBox(height: AppSpacing.lg),
          action!,
        ],
      ],
    );
  }
}

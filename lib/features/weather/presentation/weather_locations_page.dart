import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/weather/data/device_location_service.dart';
import 'package:lifehub/features/weather/data/weather_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class WeatherLocationsPage extends ConsumerStatefulWidget {
  const WeatherLocationsPage({super.key});

  @override
  ConsumerState<WeatherLocationsPage> createState() =>
      _WeatherLocationsPageState();
}

class _WeatherLocationsPageState extends ConsumerState<WeatherLocationsPage> {
  final locationService = DeviceLocationService();
  WeatherRepository? _repository;
  AppDatabase? _repositoryDb;
  int revision = 0;
  bool locating = false;
  String? message;

  WeatherRepository _getRepository(AppDatabase db) {
    if (_repository != null && identical(_repositoryDb, db)) {
      return _repository!;
    }
    _repository?.dispose();
    _repositoryDb = db;
    _repository = WeatherRepository(db);
    return _repository!;
  }

  @override
  void dispose() {
    _repository?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final repository = _getRepository(ref.watch(databaseProvider));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('天气')),
        actions: [
          IconButton(
            tooltip: tr('添加备用地区'),
            onPressed: () => _search(repository),
            icon: const Icon(Icons.add_location_alt_outlined),
          ),
          if (locating)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: tr('定位并刷新当前天气'),
              onPressed: () => _locate(repository),
              icon: const Icon(Icons.my_location),
            ),
        ],
      ),
      body: FutureBuilder<List<WeatherLocationEntry>>(
        key: ValueKey(revision),
        future: repository.locations(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 40,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: 10),
                    Text(tr('天气地区加载失败，请重试')),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () => setState(() => revision++),
                      child: Text(tr('重试')),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final values = snapshot.data!;
          final defaultLocation = values.isEmpty
              ? null
              : values.firstWhere(
                  (row) => row.isDefault,
                  orElse: () => values.first,
                );

          return RefreshIndicator(
            onRefresh: () {
              repository.clearMemoryCache();
              return _locate(repository);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                if (values.isEmpty)
                  Card(
                    elevation: 0,
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: BorderSide(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: isDark ? 0.45 : 0.6,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 36,
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer.withValues(
                                alpha: isDark ? 0.4 : 0.65,
                              ),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.wb_sunny_outlined,
                              size: 34,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            tr('暂未添加天气地区'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            tr('开启定位可自动获取当前城市天气，或手动搜索添加全国 3000+ 区县城市。'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              FilledButton.icon(
                                onPressed:
                                    locating ? null : () => _locate(repository),
                                icon: locating
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.my_location, size: 18),
                                label: Text(locating ? tr('定位中...') : tr('定位当前城市')),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _search(repository),
                                icon: const Icon(Icons.search, size: 18),
                                label: Text(tr('手动搜索地区')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  _WeatherHeroCard(
                    repository: repository,
                    location: defaultLocation!,
                    statusMessage: message,
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('地区管理 ({0})', [values.length]),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => _search(repository),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(tr('添加地区')),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (values.length == 1)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      color: colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: colorScheme.outlineVariant.withValues(
                            alpha: isDark ? 0.4 : 0.5,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 17,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tr('当前仅关注了 1 个地区，可点击右上角「添加地区」添加备用城市天气。'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final value in values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        elevation: 0,
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(
                            color: value.isDefault
                                ? colorScheme.primary.withValues(
                                    alpha: isDark ? 0.55 : 0.45,
                                  )
                                : colorScheme.outlineVariant.withValues(
                                    alpha: isDark ? 0.42 : 0.55,
                                  ),
                            width: value.isDefault ? 1.3 : 1.0,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () =>
                              _showLocationWeatherDialog(repository, value),
                          onLongPress: () =>
                              _confirmDeleteLocation(repository, value),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: value.isDefault
                                        ? colorScheme.primaryContainer
                                            .withValues(
                                            alpha: isDark ? 0.5 : 0.75,
                                          )
                                        : colorScheme.surfaceContainerHighest
                                            .withValues(alpha: 0.75),
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    value.isDefault
                                        ? Icons.home_rounded
                                        : Icons.location_city_rounded,
                                    color: value.isDefault
                                        ? colorScheme.primary
                                        : colorScheme.onSurfaceVariant,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            value.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (value.isDefault)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: colorScheme.primary
                                                    .withValues(
                                                  alpha: isDark ? 0.22 : 0.12,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                tr('当前主城'),
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: colorScheme.primary,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      Builder(
                                        builder: (context) {
                                          final hierarchy =
                                              formatLocationHierarchy(value);
                                          if (hierarchy.isEmpty) {
                                            return const SizedBox.shrink();
                                          }
                                          return Padding(
                                            padding:
                                                const EdgeInsets.only(top: 3),
                                            child: Text(
                                              hierarchy,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                color: colorScheme.outline,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _WeatherTileSummary(
                                      repository: repository,
                                      location: value,
                                    ),
                                    if (!value.isDefault) ...[
                                      const SizedBox(height: 4),
                                      FilledButton.tonal(
                                        onPressed: () async {
                                          await repository.setDefault(value.id);
                                          if (mounted) {
                                            setState(() => revision++);
                                          }
                                        },
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          textStyle: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        child: Text(tr('设为主城')),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _locate(WeatherRepository repository) async {
    setState(() {
      locating = true;
      message = null;
    });
    try {
      final coordinates = await locationService.current();
      final draft = await repository.locationFromCoordinates(
        coordinates.latitude,
        coordinates.longitude,
        name: coordinates.name,
        country: coordinates.country,
        admin1: coordinates.admin1,
        admin2: coordinates.admin2,
        admin3: coordinates.admin3,
        admin4: coordinates.admin4,
      );
      final existing = await repository.locations();
      WeatherLocationEntry location;
      if (existing.any((row) =>
          (row.latitude - coordinates.latitude).abs() < 0.001 &&
          (row.longitude - coordinates.longitude).abs() < 0.001)) {
        location = existing.firstWhere((row) =>
            (row.latitude - coordinates.latitude).abs() < 0.001 &&
            (row.longitude - coordinates.longitude).abs() < 0.001);
        await repository.setDefault(location.id);
      } else {
        location = await repository.saveLocation(draft, makeDefault: true);
      }
      repository.clearMemoryCache();
      await repository.current(location);
      if (!mounted) return;
      setState(() {
        locating = false;
        message = tr('已按当前位置刷新天气');
        revision++;
      });
    } on DeviceLocationException catch (error) {
      if (!mounted) return;
      final value = switch (error.failure) {
        DeviceLocationFailure.serviceDisabled => tr('请先开启手机定位服务'),
        DeviceLocationFailure.denied => tr('未获得定位权限，可重新授权或使用备用地区'),
        DeviceLocationFailure.deniedForever => tr('定位权限已被永久拒绝，请到系统设置中开启'),
      };
      setState(() {
        locating = false;
        message = value;
      });
      if (error.failure == DeviceLocationFailure.deniedForever) {
        await _showSettings();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        locating = false;
        message = tr('当前无法刷新；如已有缓存，仍会显示上次天气');
        revision++;
      });
    }
  }

  Future<void> _showSettings() async {
    final open = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('开启定位权限')),
            content: Text(tr('天气需要“使用期间位置”权限。可前往系统设置开启，不需要后台定位。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('去设置')),
              ),
            ],
          ),
        ) ??
        false;
    if (open) await locationService.openSettings();
  }

  Future<void> _search(WeatherRepository repository) async {
    final controller = TextEditingController();
    var results = const <WeatherLocationDraft>[];
    var loading = false;
    String? error;
    Timer? debounceTimer;

    final selected = await showDialog<WeatherLocationDraft>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final colorScheme = Theme.of(context).colorScheme;
          final dialogHeight =
              (MediaQuery.sizeOf(context).height * 0.56).clamp(280.0, 460.0);

          void doSearch(String query) {
            final val = query.trim();
            if (val.length < 2) {
              setDialogState(() {
                results = const [];
                error = null;
                loading = false;
              });
              return;
            }
            setDialogState(() {
              loading = true;
              error = null;
            });
            repository.searchDistricts(val).then((items) {
              if (!context.mounted) return;
              setDialogState(() {
                results = items;
                loading = false;
                error = items.isEmpty ? tr('没有找到，请尝试更简短或更完整的区县名称') : null;
              });
            }).catchError((_) {
              if (!context.mounted) return;
              setDialogState(() {
                results = const [];
                loading = false;
                error = tr('联网搜索失败，请检查网络后重试');
              });
            });
          }

          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.search_rounded, size: 22),
                SizedBox(width: 8),
                Text(tr('搜索备用地区')),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: dialogHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: tr('输入区、县或城市名 (如 柘城、呈贡、海淀)'),
                      prefixIcon: const Icon(Icons.location_searching),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          controller.clear();
                          setDialogState(() {
                            results = const [];
                            error = null;
                          });
                        },
                      ),
                    ),
                    onChanged: (text) {
                      debounceTimer?.cancel();
                      debounceTimer =
                          Timer(const Duration(milliseconds: 250), () {
                        doSearch(text);
                      });
                    },
                    onSubmitted: (text) => doSearch(text),
                  ),
                  if (loading) const LinearProgressIndicator(),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: colorScheme.error,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (results.isEmpty && controller.text.trim().isEmpty) ...[
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        tr('🔥 热门及常查地区：'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        tr('北京'),
                        tr('上海'),
                        tr('广州'),
                        tr('深圳'),
                        tr('杭州'),
                        tr('成都'),
                        tr('柘城'),
                        tr('呈贡'),
                        tr('商丘'),
                        tr('昆明'),
                      ]
                          .map(
                            (tag) => ActionChip(
                              label: Text(
                                tag,
                                style: const TextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                controller.text = tag;
                                doSearch(tag);
                              },
                            ),
                          )
                          .toList(),
                    ),
                    const Divider(height: 20),
                    Text(
                      tr('💡 提示：支持全国 3700+ 省市县区离线即刻检索，即使偏远区县亦能精准匹配。'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  Expanded(
                    child: ListView.separated(
                      separatorBuilder: (context, index) =>
                          const Divider(height: 1),
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final item = results[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          leading: const Icon(
                            Icons.location_on_outlined,
                            size: 20,
                          ),
                          title: Text(
                            item.name,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            item.displayName,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onTap: () => Navigator.pop(context, item),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('取消')),
              ),
            ],
          );
        },
      ),
    );
    debounceTimer?.cancel();
    controller.dispose();
    if (selected == null) return;
    final saved = await repository.saveLocation(selected);
    try {
      await repository.current(saved);
    } catch (_) {}
    if (mounted) setState(() => revision++);
  }

  Future<void> _showLocationWeatherDialog(
    WeatherRepository repository,
    WeatherLocationEntry location,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _WeatherHeroCard(
                repository: repository,
                location: location,
                isPopup: true,
                onSetDefault: !location.isDefault
                    ? () async {
                        Navigator.pop(dialogCtx);
                        await repository.setDefault(location.id);
                        if (!mounted) return;
                        setState(() => revision++);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(tr('已将「{0}」设为主城', [location.name])),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    : null,
              ),
              const SizedBox(height: 14),
              CircleAvatar(
                radius: 20,
                backgroundColor: Colors.black.withValues(alpha: 0.55),
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 20),
                  onPressed: () => Navigator.pop(dialogCtx),
                  tooltip: tr('关闭'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteLocation(
    WeatherRepository repository,
    WeatherLocationEntry location,
  ) async {
    HapticFeedback.mediumImpact();
    if (location.isDefault) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('「{0}」是当前主城，不可删除。如需删除请先将其他地区设为主城。', [location.name])),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final colorScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: colorScheme.error,
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(tr('删除地区')),
          ],
        ),
        content: Text(tr('确定要删除备用地区「{0}」吗？\n删除后可随时通过右上角重新添加。', [location.name])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('删除')),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await repository.deleteLocation(location.id);
      if (mounted) {
        setState(() => revision++);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('已删除地区「{0}」', [location.name])),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }
}

/// Formats administrative divisions concisely up to city-level,
/// removing redundant country prefixes for Chinese cities to avoid ellipses.
String formatLocationHierarchy(WeatherLocationEntry location) {
  final country = location.country?.trim();
  final a1 = location.admin1?.trim();
  final a2 = location.admin2?.trim();
  final name = location.name.trim();

  final parts = <String>[];

  if (country != null && country.isNotEmpty && country != '中国') {
    parts.add(country);
  }

  if (a1 != null && a1.isNotEmpty) {
    final isDirectCity = (a1.contains('北京') ||
        a1.contains('上海') ||
        a1.contains('天津') ||
        a1.contains('重庆'));
    if (isDirectCity) {
      final cityName = a1.endsWith('市') ? a1 : tr('{0}市', [a1]);
      if (name != cityName) {
        parts.add(cityName);
      }
    } else {
      parts.add(a1);
      if (a2 != null && a2.isNotEmpty && a2 != a1 && a2 != name) {
        parts.add(a2);
      }
    }
  } else if (a2 != null && a2.isNotEmpty && a2 != name) {
    parts.add(a2);
  }

  if (parts.isEmpty) {
    if (a1 != null &&
        (a1.contains('北京') ||
            a1.contains('上海') ||
            a1.contains('天津') ||
            a1.contains('重庆'))) {
      return tr('直辖市');
    }
    if (country != null && country.isNotEmpty && country != '中国') {
      return country;
    }
    return '';
  }

  return parts.join(' · ');
}

class _WeatherTileSummary extends StatelessWidget {
  const _WeatherTileSummary({
    required this.repository,
    required this.location,
  });

  final WeatherRepository repository;
  final WeatherLocationEntry location;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<CurrentWeather>(
      future: repository.current(location),
      builder: (context, snapshot) {
        final weather = snapshot.data;
        if (weather == null) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _weatherIcon(weather.weatherCode),
              size: 16,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 4),
            Text(
              '${weather.temperature.round()}°',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 3),
            Text(
              _weatherText(weather.weatherCode),
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.outline,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _WeatherHeroCard extends StatelessWidget {
  const _WeatherHeroCard({
    required this.repository,
    required this.location,
    this.statusMessage,
    this.isPopup = false,
    this.onSetDefault,
  });

  final WeatherRepository repository;
  final WeatherLocationEntry location;
  final String? statusMessage;
  final bool isPopup;
  final VoidCallback? onSetDefault;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return FutureBuilder<CurrentWeather>(
      future: repository.current(location),
      builder: (context, snapshot) {
        final value = snapshot.data;
        if (value == null) {
          return Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(
                color: colorScheme.outlineVariant.withValues(
                  alpha: isDark ? 0.45 : 0.6,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(
                        alpha: isDark ? 0.4 : 0.65,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      snapshot.hasError
                          ? Icons.cloud_off_outlined
                          : Icons.wb_cloudy_outlined,
                      size: 24,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              location.name,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    location.isDefault
                                        ? Icons.near_me
                                        : Icons.location_on_outlined,
                                    size: 11,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    location.isDefault ? tr('当前主城') : tr('备用地区'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Builder(
                          builder: (context) {
                            final hierarchy = formatLocationHierarchy(location);
                            if (hierarchy.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return Text(
                              hierarchy,
                              style: TextStyle(
                                color: colorScheme.outline,
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          snapshot.hasError
                              ? tr('天气拉取失败，请检查网络后刷新')
                              : tr('正在获取实时气象数据...'),
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                        if (onSetDefault != null) ...[
                          const SizedBox(height: 10),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: onSetDefault,
                            child: Text(tr('设为主城')),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final tips = <String>[];
        if (value.precipitationProbability >= 30 ||
            (value.weatherCode >= 51 && value.weatherCode <= 82)) {
          tips.add(tr('☂️ 建议带伞（降雨概率{0}%）', [value.precipitationProbability]));
        }
        final tempDiff = value.maximumTemperature - value.minimumTemperature;
        if (tempDiff >= 10) {
          tips.add(tr('🧥 昼夜温差大（{0}℃），注意添衣', [tempDiff.round()]));
        }
        if (value.weatherCode <= 1 && value.maximumTemperature >= 26) {
          tips.add(tr('🧴 阳光充足，注意防晒补水'));
        }
        if (value.windSpeed >= 20) {
          tips.add(tr('💨 风力较大（{0}km/h），外出防风', [value.windSpeed.toStringAsFixed(0)]));
        }
        if (value.airQualityIndex != null && value.airQualityIndex! <= 50) {
          tips.add(tr('🍃 空气优良，适合外出通风'));
        }

        return Container(
          decoration: BoxDecoration(
            gradient: _weatherGradient(value.weatherCode),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.14),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                location.name,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      location.isDefault
                                          ? Icons.near_me
                                          : Icons.location_on_outlined,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      location.isDefault ? tr('当前主城') : tr('备用地区'),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Builder(
                            builder: (context) {
                              final hierarchy =
                                  formatLocationHierarchy(location);
                              if (hierarchy.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                hierarchy,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.82),
                                  fontSize: 12,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    if (onSetDefault != null) ...[
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: onSetDefault,
                        icon: const Icon(Icons.home_outlined, size: 16),
                        label: Text(tr('设为主城')),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.24),
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 0,
                          ),
                        ),
                      ),
                    ] else if (value.stale) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          tr('离线缓存'),
                          style: TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      '${value.temperature.round()}°',
                      style: const TextStyle(
                        fontSize: 52,
                        fontWeight: FontWeight.w300,
                        color: Colors.white,
                        height: 1.0,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _weatherIcon(value.weatherCode),
                                color: Colors.white,
                                size: 24,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  _weatherText(value.weatherCode),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tr('体感 {0}° · 高 {1}° / 低 {2}°', [value.apparentTemperature.round(), value.maximumTemperature.round(), value.minimumTemperature.round()]),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 12,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _metricCapsule(
                        Icons.water_drop_outlined,
                        tr('湿度'),
                        '${value.humidity}%',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricCapsule(
                        Icons.air_rounded,
                        tr('风速'),
                        '${value.windSpeed.toStringAsFixed(1)} km/h',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricCapsule(
                        Icons.umbrella_outlined,
                        tr('降水率'),
                        '${value.precipitationProbability}%',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _metricCapsule(
                        Icons.energy_savings_leaf_outlined,
                        tr('空气'),
                        _aqi(value.airQualityIndex),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricCapsule(
                        Icons.wb_twilight_rounded,
                        tr('日出'),
                        DateFormat('HH:mm').format(value.sunrise),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricCapsule(
                        Icons.nightlight_outlined,
                        tr('日落'),
                        DateFormat('HH:mm').format(value.sunset),
                      ),
                    ),
                  ],
                ),
                if (tips.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: tips
                        .map(
                          (tip) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              tip,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 12,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        tr('{0}更新于 {1}', [value.stale ? tr('离线显示 · ') : '', DateFormat(tr('M月d日 HH:mm')).format(value.fetchedAt.toLocal())]),
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.78),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                if (statusMessage != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      statusMessage!,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.94),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _metricCapsule(IconData icon, String label, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: Colors.white.withValues(alpha: 0.9)),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.76),
                  ),
                ),
                Text(
                  val,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

LinearGradient _weatherGradient(int weatherCode) {
  if (weatherCode == 0) {
    return const LinearGradient(
      colors: [Color(0xFF1D4ED8), Color(0xFF3B82F6), Color(0xFF60A5FA)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  } else if (weatherCode <= 3) {
    return const LinearGradient(
      colors: [Color(0xFF334155), Color(0xFF475569), Color(0xFF64748B)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  } else if (weatherCode >= 51 && weatherCode <= 82) {
    return const LinearGradient(
      colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF334155)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  } else if (weatherCode >= 95) {
    return const LinearGradient(
      colors: [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF4338CA)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  } else if ((weatherCode >= 71 && weatherCode <= 77) ||
      (weatherCode >= 85 && weatherCode <= 86)) {
    return const LinearGradient(
      colors: [Color(0xFF1E293B), Color(0xFF334155), Color(0xFF475569)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
  return const LinearGradient(
    colors: [Color(0xFF1E40AF), Color(0xFF2563EB), Color(0xFF3B82F6)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

String _weatherText(int code) => switch (code) {
      0 => tr('晴'),
      1 || 2 => tr('少云'),
      3 => tr('阴'),
      45 || 48 => tr('雾'),
      >= 51 && <= 67 => tr('雨'),
      >= 71 && <= 77 => tr('雪'),
      >= 80 && <= 82 => tr('阵雨'),
      >= 85 && <= 86 => tr('阵雪'),
      >= 95 => tr('雷暴'),
      _ => tr('天气变化'),
    };

IconData _weatherIcon(int code) => switch (code) {
      0 => Icons.wb_sunny_outlined,
      1 || 2 => Icons.wb_cloudy_outlined,
      3 || 45 || 48 => Icons.cloud_outlined,
      >= 71 && <= 77 || >= 85 && <= 86 => Icons.ac_unit,
      >= 95 => Icons.thunderstorm_outlined,
      >= 51 && <= 82 => Icons.water_drop_outlined,
      _ => Icons.cloud_queue,
    };

String _aqi(int? value) {
  if (value == null) return tr('未知');
  return switch (value) {
    <= 50 => tr('优 ({0})', [value]),
    <= 100 => tr('良 ({0})', [value]),
    <= 150 => tr('轻度 ({0})', [value]),
    <= 200 => tr('中度 ({0})', [value]),
    _ => tr('差 ({0})', [value]),
  };
}

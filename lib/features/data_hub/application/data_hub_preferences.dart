import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class DataHubLayout {
  const DataHubLayout({
    required this.order,
    this.pinned = const <String>{},
    this.hidden = const <String>{},
  });

  final List<String> order;
  final Set<String> pinned;
  final Set<String> hidden;

  List<String> get visibleOrder => <String>[
        ...order.where((id) => pinned.contains(id) && !hidden.contains(id)),
        ...order.where((id) => !pinned.contains(id) && !hidden.contains(id)),
      ];

  DataHubLayout copyWith({
    List<String>? order,
    Set<String>? pinned,
    Set<String>? hidden,
  }) =>
      DataHubLayout(
        order: order ?? this.order,
        pinned: pinned ?? this.pinned,
        hidden: hidden ?? this.hidden,
      );
}

class DataHubPreset {
  const DataHubPreset({
    required this.id,
    required this.title,
    required this.description,
    this.pinned = const <String>{},
    this.hidden = const <String>{},
    this.keepOnlyVisible,
  });

  final String id;
  final String title;
  final String description;
  final Set<String> pinned;
  final Set<String> hidden;
  final Set<String>? keepOnlyVisible;

  static List<DataHubPreset> get presets => <DataHubPreset>[
    DataHubPreset(
      id: 'all',
      title: tr('全量模式'),
      description: tr('展示全部模块，完整体验所有功能'),
    ),
    DataHubPreset(
      id: 'student',
      title: tr('学生模式'),
      description: tr('置顶课程表、任务、专注、复盘与阅读'),
      pinned: {'courses', 'tasks', 'focus', 'reviews', 'reading', 'inbox'},
      hidden: {
        'household',
        'credentials',
        'lifecycle_guide',
        'consumer_guide',
        'drug_info',
        'medication',
      },
    ),
    DataHubPreset(
      id: 'worker',
      title: tr('上班族模式'),
      description: tr('置顶任务、项目、晚间规划、财务与快递'),
      pinned: {'tasks', 'projects', 'evening', 'finance', 'reviews', 'parcels'},
      hidden: {'courses', 'lifecycle_guide', 'matches', 'entertainment'},
    ),
    DataHubPreset(
      id: 'minimal',
      title: tr('极简模式'),
      description: tr('只保留核心高频入口，其余收起隐藏'),
      pinned: {'evening', 'tasks', 'lists', 'habits', 'finance', 'library', 'reviews'},
      keepOnlyVisible: {
        'evening',
        'tasks',
        'lists',
        'habits',
        'finance',
        'library',
        'reviews',
        'archive',
      },
    ),
  ];

  static DataHubPreset? byId(String? id) {
    if (id == null) return null;
    for (final preset in presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  DataHubLayout buildLayout(List<String> available) {
    final availableSet = available.toSet();
    final validPinned = pinned.where(availableSet.contains).toSet();
    Set<String> validHidden;
    if (keepOnlyVisible != null) {
      final keep = keepOnlyVisible!.where(availableSet.contains).toSet();
      validHidden = keep.isEmpty
          ? const <String>{}
          : availableSet.where((id) => !keep.contains(id)).toSet();
    } else {
      validHidden = hidden
          .where((id) => availableSet.contains(id) && !validPinned.contains(id))
          .toSet();
    }
    if (validHidden.length >= available.length) {
      validHidden = const <String>{};
    }
    return DataHubLayout(
      order: List<String>.of(available),
      pinned: validPinned,
      hidden: validHidden,
    );
  }
}

class DataHubPreferences {
  DataHubPreferences(this._preferences);

  static const orderKey = 'lifehub.data_hub.order';
  static const pinnedKey = 'lifehub.data_hub.pinned';
  static const hiddenKey = 'lifehub.data_hub.hidden';
  final SharedPreferences _preferences;

  DataHubLayout loadLayout(List<String> available) {
    final availableSet = available.toSet();
    final storedOrder =
        _preferences.getStringList(orderKey) ?? const <String>[];
    final order = <String>[];
    for (final id in storedOrder) {
      if (availableSet.contains(id) && !order.contains(id)) order.add(id);
    }
    for (final id in available) {
      if (!order.contains(id)) order.add(id);
    }

    Set<String> normalized(String key) =>
        (_preferences.getStringList(key) ?? const <String>[])
            .where(availableSet.contains)
            .toSet();

    return DataHubLayout(
      order: order,
      pinned: normalized(pinnedKey),
      hidden: normalized(hiddenKey),
    );
  }

  Future<void> saveLayout(DataHubLayout layout) async {
    await _preferences.setStringList(orderKey, layout.order);
    await _preferences.setStringList(
      pinnedKey,
      layout.order.where(layout.pinned.contains).toList(),
    );
    await _preferences.setStringList(
      hiddenKey,
      layout.order.where(layout.hidden.contains).toList(),
    );
  }

  Future<DataHubLayout> applyPreset(
    DataHubPreset preset,
    List<String> available,
  ) async {
    final layout = preset.buildLayout(available);
    await saveLayout(layout);
    return layout;
  }

  Future<void> reset() async {
    await _preferences.remove(orderKey);
    await _preferences.remove(pinnedKey);
    await _preferences.remove(hiddenKey);
  }
}

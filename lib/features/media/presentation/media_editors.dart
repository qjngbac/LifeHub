import 'package:flutter/material.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/media/application/media_cover_storage.dart';
import 'package:lifehub/features/media/application/media_preferences.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/features/media/presentation/media_ui_helpers.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

enum _MediaAddAction { single, series }

/// 系列优先的添加入口：先选“新建系列/合集”或“添加单部作品”。
///
/// 返回新建的系列；如果用户添加的是独立作品或取消则返回 null。
Future<MediaSeriesEntry?> showMediaAddFlow(
  BuildContext context,
  MediaRepository repository, {
  MediaCategory? presetCategory,
  MediaPreferences? preferences,
}) async {
  final preferenceStore =
      preferences ?? MediaPreferences(await SharedPreferences.getInstance());
  if (!context.mounted) return null;
  final action = await showModalBottomSheet<_MediaAddAction>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.video_library_outlined),
              title: Text(tr('新建系列 / 合集')),
              subtitle: Text(tr('多季番、剧场版、电视剧合集聚合到一个系列')),
              onTap: () => Navigator.pop(sheetContext, _MediaAddAction.series),
            ),
            ListTile(
              leading: const Icon(Icons.movie_outlined),
              title: Text(tr('添加单部作品')),
              subtitle: Text(tr('电影、单季剧或独立观看记录')),
              onTap: () => Navigator.pop(sheetContext, _MediaAddAction.single),
            ),
          ],
        ),
      ),
    ),
  );
  if (action == null || !context.mounted) return null;
  if (action == _MediaAddAction.series) {
    return showMediaSeriesEditor(
      context,
      repository,
      presetCategory: presetCategory,
      preferences: preferenceStore,
    );
  }
  await showMediaEntryEditor(
    context,
    repository,
    presetCategory: presetCategory,
    preferences: preferenceStore,
  );
  return null;
}

Future<MediaSeriesEntry?> showMediaSeriesEditor(
  BuildContext context,
  MediaRepository repository, {
  MediaSeriesEntry? existing,
  MediaCategory? presetCategory,
  MediaPreferences? preferences,
}) async {
  final preferenceStore =
      preferences ?? MediaPreferences(await SharedPreferences.getInstance());
  if (!context.mounted) return null;
  final initialCategory = existing == null
      ? presetCategory ?? preferenceStore.loadCategory() ?? MediaCategory.tv
      : MediaCategory.fromDb(existing.category);
  final draft = await showDialog<MediaSeriesDraft>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MediaSeriesFormDialog(
      existing: existing,
      initialCategory: initialCategory,
    ),
  );
  if (draft == null) return null;
  final result = existing == null
      ? await repository.createSeries(draft)
      : await repository.updateSeries(existing.id, draft);
  if (existing != null &&
      existing.coverPath != null &&
      existing.coverPath != draft.coverPath) {
    await MediaCoverStorage.deleteIfManaged(existing.coverPath);
  }
  if (existing == null) {
    await preferenceStore.saveSelection(category: draft.category);
  }
  return result;
}

class _MediaSeriesFormDialog extends StatefulWidget {
  const _MediaSeriesFormDialog({
    required this.initialCategory,
    this.existing,
  });

  final MediaSeriesEntry? existing;
  final MediaCategory initialCategory;

  @override
  State<_MediaSeriesFormDialog> createState() => _MediaSeriesFormDialogState();
}

class _MediaSeriesFormDialogState extends State<_MediaSeriesFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _year;
  late final TextEditingController _rating;
  late final TextEditingController _note;
  late MediaCategory _category;
  String? _coverPath;
  final _tempCovers = <String>[];
  var _pickingCover = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _title = TextEditingController(text: existing?.title);
    _description = TextEditingController(text: existing?.description);
    _year = TextEditingController(text: existing?.releaseYear?.toString());
    _rating = TextEditingController(text: existing?.rating?.toString());
    _note = TextEditingController(text: existing?.note);
    _category = widget.initialCategory;
    _coverPath = existing?.coverPath;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _year.dispose();
    _rating.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    if (_pickingCover) return;
    setState(() => _pickingCover = true);
    try {
      final path = await MediaCoverStorage.pickAndSaveCover();
      if (path != null && mounted) {
        _tempCovers.add(path);
        setState(() => _coverPath = path);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('导入封面失败：{0}', [error]))));
      }
    } finally {
      if (mounted) setState(() => _pickingCover = false);
    }
  }

  Future<void> _cancel() async {
    for (final path in _tempCovers) {
      await MediaCoverStorage.deleteIfManaged(path);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    for (final path in _tempCovers) {
      if (path != _coverPath) {
        await MediaCoverStorage.deleteIfManaged(path);
      }
    }
    if (!mounted) return;
    Navigator.pop(
      context,
      MediaSeriesDraft(
        title: _title.text,
        category: _category,
        description: _description.text,
        coverPath: _coverPath,
        releaseYear: _optionalInt(_year.text),
        rating: _optionalDouble(_rating.text),
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return KeyboardSafeFormDialog(
      title: Text(existing == null ? tr('添加系列') : tr('修改系列')),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            TextFormField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('系列名称 *')),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? tr('请填写系列名称') : null,
            ),
            DropdownButtonFormField<MediaCategory>(
              initialValue: _category,
              decoration: InputDecoration(labelText: tr('分类')),
              items: MediaCategory.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value.label),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _category = value);
              },
            ),
            const SizedBox(height: 10),
            _CoverPickerRow(
              category: _category,
              coverPath: _coverPath,
              picking: _pickingCover,
              onPick: _pickCover,
              onClear: () => setState(() => _coverPath = null),
            ),
            ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              initiallyExpanded:
                  existing != null &&
                  (existing.description != null ||
                      existing.releaseYear != null ||
                      existing.rating != null ||
                      existing.note != null),
              title: Text(tr('更多信息')),
              children: [
                TextFormField(
                  controller: _description,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: tr('简介（可选）')),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _year,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: tr('年份')),
                        validator: _optionalIntegerValidator,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _rating,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr('评分 0～10'),
                        ),
                        validator: _ratingValidator,
                      ),
                    ),
                  ],
                ),
                TextFormField(
                  controller: _note,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: tr('备注（可选）')),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: Text(tr('取消'))),
        FilledButton(onPressed: _save, child: Text(tr('保存'))),
      ],
    );
  }
}

/// 独立全屏作品表单页包装器（向下兼容所有既有调用与测试）。
Future<MediaEntry?> showMediaEntryEditor(
  BuildContext context,
  MediaRepository repository, {
  MediaEntry? existing,
  MediaCategory? presetCategory,
  String? presetSeriesId,
  MediaPreferences? preferences,
}) async {
  final preferenceStore =
      preferences ?? MediaPreferences(await SharedPreferences.getInstance());
  final allSeries = await repository.listSeries();
  var category = existing == null
      ? presetCategory ?? preferenceStore.loadCategory() ?? MediaCategory.tv
      : MediaCategory.fromDb(existing.category);
  var entryType = existing == null
      ? preferenceStore.loadEntryType() ??
            (category == MediaCategory.movie
                ? MediaEntryType.movie
                : MediaEntryType.season)
      : MediaEntryType.fromDb(existing.entryType);
  final allowedTypes = _entryTypesFor(category);
  if (!allowedTypes.contains(entryType)) {
    entryType = category == MediaCategory.movie
        ? MediaEntryType.movie
        : MediaEntryType.season;
  }
  final seriesId = existing?.seriesId ?? presetSeriesId;
  var initialSeasonNumber = existing?.seasonNumber;
  if (existing == null &&
      entryType == MediaEntryType.season &&
      seriesId != null) {
    initialSeasonNumber = await repository.nextSeasonNumber(seriesId);
  }
  if (!context.mounted) return null;

  return Navigator.push<MediaEntry?>(
    context,
    MaterialPageRoute(
      builder: (_) => MediaEntryFormPage(
        repository: repository,
        preferences: preferenceStore,
        initialSeriesList: allSeries,
        initialCategory: category,
        initialEntryType: entryType,
        initialSeriesId: seriesId,
        initialSeasonNumber: initialSeasonNumber,
        existing: existing,
      ),
    ),
  );
}

class MediaEntryFormPage extends StatefulWidget {
  const MediaEntryFormPage({
    required this.repository,
    required this.preferences,
    required this.initialSeriesList,
    required this.initialCategory,
    required this.initialEntryType,
    this.initialSeriesId,
    this.initialSeasonNumber,
    this.existing,
    super.key,
  });

  final MediaRepository repository;
  final MediaPreferences preferences;
  final List<MediaSeriesEntry> initialSeriesList;
  final MediaCategory initialCategory;
  final MediaEntryType initialEntryType;
  final String? initialSeriesId;
  final int? initialSeasonNumber;
  final MediaEntry? existing;

  @override
  State<MediaEntryFormPage> createState() => _MediaEntryFormPageState();
}

class _MediaEntryFormPageState extends State<MediaEntryFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final List<MediaSeriesEntry> _allSeries;
  late MediaCategory _category;
  late MediaEntryType _entryType;
  String? _seriesId;
  late MediaWatchStatus _status;
  String? _coverPath;
  final _tempCovers = <String>[];
  var _pickingCover = false;
  var _saving = false;

  late final TextEditingController _title;
  late final TextEditingController _subtitle;
  late final TextEditingController _total;
  late final TextEditingController _completed;
  late final TextEditingController _durationMinutes;
  late final TextEditingController _positionMinutes;
  late final TextEditingController _seasonNumber;
  late final TextEditingController _year;
  late final TextEditingController _rating;
  late final TextEditingController _description;
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _allSeries = [...widget.initialSeriesList];
    _category = widget.initialCategory;
    _entryType = widget.initialEntryType;
    _seriesId = widget.initialSeriesId;
    _status = existing == null
        ? MediaWatchStatus.plan
        : MediaWatchStatus.fromDb(existing.watchStatus);
    _coverPath = existing?.coverPath;

    _title = TextEditingController(
      text:
          existing?.title ??
          (widget.initialSeasonNumber == null
              ? null
              : tr('第{0}季', [widget.initialSeasonNumber])),
    );
    _subtitle = TextEditingController(text: existing?.subtitle);
    _total = TextEditingController(text: existing?.totalEpisodes?.toString());
    _completed = TextEditingController(
      text: existing?.completedEpisodes.toString() ?? '0',
    );
    _durationMinutes = TextEditingController(
      text: existing?.durationSeconds == null
          ? null
          : (existing!.durationSeconds! ~/ 60).toString(),
    );
    _positionMinutes = TextEditingController(
      text: existing == null
          ? '0'
          : (existing.playbackPositionSeconds ~/ 60).toString(),
    );
    _seasonNumber = TextEditingController(
      text: widget.initialSeasonNumber?.toString() ?? '',
    );
    _year = TextEditingController(text: existing?.releaseYear?.toString());
    _rating = TextEditingController(text: existing?.rating?.toString());
    _description = TextEditingController(text: existing?.description);
    _note = TextEditingController(text: existing?.note);
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _total.dispose();
    _completed.dispose();
    _durationMinutes.dispose();
    _positionMinutes.dispose();
    _seasonNumber.dispose();
    _year.dispose();
    _rating.dispose();
    _description.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _selectSeries(String? value) async {
    if (widget.existing == null && _entryType == MediaEntryType.season) {
      final next = value == null
          ? null
          : await widget.repository.nextSeasonNumber(value);
      if (!mounted) return;
      setState(() {
        _seriesId = value;
        _seasonNumber.text = next?.toString() ?? '';
        final currentTitle = _title.text.trim();
        if (next != null &&
            (currentTitle.isEmpty ||
                RegExp(r'^第\s*\d+\s*季$').hasMatch(currentTitle))) {
          _title.text = tr('第{0}季', [next]);
        }
      });
      return;
    }
    setState(() => _seriesId = value);
  }

  Future<void> _pickCover() async {
    if (_pickingCover) return;
    setState(() => _pickingCover = true);
    try {
      final path = await MediaCoverStorage.pickAndSaveCover();
      if (path != null && mounted) {
        _tempCovers.add(path);
        setState(() => _coverPath = path);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('导入封面失败：{0}', [error]))));
      }
    } finally {
      if (mounted) setState(() => _pickingCover = false);
    }
  }

  Future<void> _cleanupUnusedTempCovers({String? keep}) async {
    for (final path in _tempCovers) {
      if (path != keep) {
        await MediaCoverStorage.deleteIfManaged(path);
      }
    }
  }

  Future<void> _cancel() async {
    await _cleanupUnusedTempCovers();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      final existing = widget.existing;
      final usesEpisodes = _entryType.usesEpisodeProgress;
      final totalEpisodes = usesEpisodes ? _optionalInt(_total.text) : null;
      final completedEpisodes = usesEpisodes
          ? int.parse(_completed.text.trim())
          : 0;
      final durationSeconds = usesEpisodes
          ? null
          : _optionalInt(_durationMinutes.text)?.let((value) => value * 60);
      final playbackSeconds = usesEpisodes
          ? 0
          : int.parse(_positionMinutes.text.trim()) * 60;

      final draft = MediaEntryDraft(
        title: _title.text,
        subtitle: _subtitle.text,
        category: _category,
        entryType: _entryType,
        seriesId: _seriesId,
        sortKey: existing?.sortKey,
        seasonNumber: _entryType == MediaEntryType.season
            ? _optionalInt(_seasonNumber.text)
            : null,
        releaseYear: _optionalInt(_year.text),
        coverPath: _coverPath,
        description: _description.text,
        watchStatus: _status,
        totalEpisodes: totalEpisodes,
        completedEpisodes: completedEpisodes,
        durationSeconds: durationSeconds,
        playbackPositionSeconds: playbackSeconds,
        lastWatchedAt: existing?.lastWatchedAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(existing!.lastWatchedAt!),
        rating: _optionalDouble(_rating.text),
        note: _note.text,
      );

      final result = existing == null
          ? await widget.repository.createEntry(draft)
          : await widget.repository.updateEntry(existing.id, draft);

      await _cleanupUnusedTempCovers(keep: _coverPath);
      if (existing != null &&
          existing.coverPath != null &&
          existing.coverPath != _coverPath) {
        await MediaCoverStorage.deleteIfManaged(existing.coverPath);
      }
      if (existing == null) {
        await widget.preferences.saveSelection(
          category: _category,
          entryType: _entryType,
        );
      }
      if (mounted) Navigator.pop(context, result);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_mediaEditorError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final series = _allSeries
        .where((item) => item.category == _category.dbValue)
        .toList();
    if (!series.any((item) => item.id == _seriesId)) {
      _seriesId = null;
    }
    final availableTypes = _entryTypesFor(_category);
    final usesEpisodes = _entryType.usesEpisodeProgress;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: tr('返回'),
            icon: const Icon(Icons.close),
            onPressed: _cancel,
          ),
          title: Text(existing == null ? tr('添加作品') : tr('修改作品')),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _cancel,
                    child: Text(tr('取消')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(tr('保存')),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _FormSectionCard(
                title: tr('基本信息'),
                children: [
                  _CoverPickerRow(
                    category: _category,
                    coverPath: _coverPath,
                    picking: _pickingCover,
                    onPick: _pickCover,
                    onClear: () => setState(() => _coverPath = null),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('media-entry-title-field'),
                    controller: _title,
                    autofocus: existing == null,
                    decoration: InputDecoration(labelText: tr('作品名称 *')),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? tr('请填写作品名称')
                        : null,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<MediaCategory>(
                    key: ValueKey('category-${_category.dbValue}'),
                    initialValue: _category,
                    decoration: InputDecoration(labelText: tr('分类')),
                    items: MediaCategory.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _category = value;
                        _seriesId = null;
                        final allowed = _entryTypesFor(value);
                        if (!allowed.contains(_entryType)) {
                          _entryType = value == MediaCategory.movie
                              ? MediaEntryType.movie
                              : MediaEntryType.season;
                        }
                        if (existing == null &&
                            _entryType == MediaEntryType.season) {
                          _seasonNumber.text = '';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey(
                            'series-${_category.dbValue}-$_seriesId-${_allSeries.length}',
                          ),
                          isExpanded: true,
                          initialValue: _seriesId,
                          decoration: InputDecoration(
                            labelText: tr('所属系列（可选）'),
                          ),
                          selectedItemBuilder: (context) => [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: MediaMarqueeText(tr('独立作品')),
                            ),
                            ...series.map(
                              (item) => Align(
                                alignment: Alignment.centerLeft,
                                child: MediaMarqueeText(item.title),
                              ),
                            ),
                          ],
                          items: [
                            DropdownMenuItem<String?>(
                              value: null,
                              child: Text(tr('独立作品')),
                            ),
                            ...series.map(
                              (item) => DropdownMenuItem<String?>(
                                value: item.id,
                                child: Text(item.title),
                              ),
                            ),
                          ],
                          onChanged: _selectSeries,
                        ),
                      ),
                      IconButton(
                        tooltip: tr('新建系列'),
                        onPressed: () async {
                          final created = await showMediaSeriesEditor(
                            context,
                            widget.repository,
                            presetCategory: _category,
                            preferences: widget.preferences,
                          );
                          if (created != null && mounted) {
                            _allSeries.add(created);
                            await _selectSeries(created.id);
                          }
                        },
                        icon: const Icon(Icons.create_new_folder_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<MediaEntryType>(
                    key: ValueKey(
                      'type-${_category.dbValue}-${_entryType.dbValue}',
                    ),
                    initialValue: _entryType,
                    decoration: InputDecoration(labelText: tr('作品类型')),
                    items: availableTypes
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) async {
                      if (value == null) return;
                      if (value == MediaEntryType.season &&
                          existing == null &&
                          _seriesId != null) {
                        setState(() => _entryType = value);
                        await _selectSeries(_seriesId);
                        return;
                      }
                      setState(() {
                        _entryType = value;
                        if (existing == null &&
                            value == MediaEntryType.season &&
                            _seriesId == null) {
                          _seasonNumber.text = '';
                        }
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _FormSectionCard(
                title: tr('观看状态与进度'),
                children: [
                  DropdownButtonFormField<MediaWatchStatus>(
                    initialValue: _status,
                    decoration: InputDecoration(labelText: tr('观看状态')),
                    items: MediaWatchStatus.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _status = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  if (usesEpisodes)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('media-entry-total-field'),
                            controller: _total,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: tr('总集数（可空）'),
                            ),
                            validator: _optionalNonNegativeValidator,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('media-entry-completed-field'),
                            controller: _completed,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: tr('已看集数'),
                            ),
                            validator: (value) {
                              final base = _requiredNonNegativeValidator(value);
                              if (base != null) return base;
                              final parsedCompleted = int.parse(value!.trim());
                              final parsedTotal = int.tryParse(
                                _total.text.trim(),
                              );
                              if (parsedTotal != null &&
                                  parsedTotal >= 0 &&
                                  parsedCompleted > parsedTotal) {
                                return tr('不能超过总集数');
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    )
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('media-entry-duration-field'),
                            controller: _durationMinutes,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: tr('总时长（分钟）'),
                            ),
                            validator: _optionalNonNegativeValidator,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('media-entry-position-field'),
                            controller: _positionMinutes,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: tr('已看位置（分钟）'),
                            ),
                            validator: (value) {
                              final base = _requiredNonNegativeValidator(value);
                              if (base != null) return base;
                              final parsedPos = int.parse(value!.trim());
                              final parsedDuration = int.tryParse(
                                _durationMinutes.text.trim(),
                              );
                              if (parsedDuration != null &&
                                  parsedDuration >= 0 &&
                                  parsedPos > parsedDuration) {
                                return tr('不能超过总时长');
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _FormSectionCard(
                title: tr('更多信息（可选）'),
                children: [
                  if (_entryType == MediaEntryType.season) ...[
                    TextFormField(
                      controller: _seasonNumber,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: tr('季序号（同系列内自动编号）'),
                      ),
                      validator: _optionalPositiveIntegerValidator,
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextFormField(
                    controller: _subtitle,
                    decoration: InputDecoration(labelText: tr('副标题（可选）')),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _year,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: tr('年份')),
                          validator: _optionalIntegerValidator,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _rating,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: tr('评分 0～10'),
                          ),
                          validator: _ratingValidator,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _description,
                    maxLines: 2,
                    decoration: InputDecoration(labelText: tr('简介（可选）')),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _note,
                    maxLines: 3,
                    decoration: InputDecoration(labelText: tr('备注（可选）')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormSectionCard extends StatelessWidget {
  const _FormSectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _CoverPickerRow extends StatelessWidget {
  const _CoverPickerRow({
    required this.category,
    required this.coverPath,
    required this.picking,
    required this.onPick,
    required this.onClear,
  });

  final MediaCategory category;
  final String? coverPath;
  final bool picking;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final hasCover = coverPath != null && coverPath!.trim().isNotEmpty;
    return Row(
      children: [
        MediaCoverThumbnail(
          category: category,
          coverPath: coverPath,
          width: 48,
          height: 68,
          borderRadius: 10,
          iconSize: 24,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: picking ? null : onPick,
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(hasCover ? tr('更换封面') : tr('选择本地封面')),
              ),
              if (hasCover)
                TextButton.icon(
                  onPressed: picking ? null : onClear,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(tr('移除封面')),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<List<MediaEntry>?> showMediaSeriesBatchEditor(
  BuildContext context,
  MediaRepository repository, {
  required MediaSeriesEntry series,
}) async {
  final nextSeason = await repository.nextSeasonNumber(series.id);
  if (!context.mounted) return null;
  final drafts = await showDialog<List<MediaEntryDraft>>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _SeasonBatchDialog(series: series, firstSeasonNumber: nextSeason),
  );
  if (drafts == null) return null;
  try {
    return await repository.createEntries(drafts);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_mediaEditorError(error))));
    }
    return null;
  }
}

/// 兼容旧调用名；实际行为已扩展为可批量添加季、剧场版、OVA、特别篇等。
Future<List<MediaEntry>?> showMediaSeasonBatchEditor(
  BuildContext context,
  MediaRepository repository, {
  required MediaSeriesEntry series,
}) => showMediaSeriesBatchEditor(context, repository, series: series);

class _SeasonBatchDialog extends StatefulWidget {
  const _SeasonBatchDialog({
    required this.series,
    required this.firstSeasonNumber,
  });

  final MediaSeriesEntry series;
  final int firstSeasonNumber;

  @override
  State<_SeasonBatchDialog> createState() => _SeasonBatchDialogState();
}

class _SeasonBatchDialogState extends State<_SeasonBatchDialog> {
  final formKey = GlobalKey<FormState>();
  final rows = <_SeriesBatchRow>[];
  late int _nextSeasonNumber;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nextSeasonNumber = widget.firstSeasonNumber;
    rows.add(_createRow());
  }

  _SeriesBatchRow _createRow() {
    final category = MediaCategory.fromDb(widget.series.category);
    final type = _defaultEntryType(category);
    final season = type == MediaEntryType.season ? _nextSeasonNumber++ : null;
    return _SeriesBatchRow(
      type: type,
      title: season == null ? '' : tr('第{0}季', [season]),
      seasonNumber: season,
    );
  }

  @override
  void dispose() {
    for (final row in rows) {
      row.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final category = MediaCategory.fromDb(widget.series.category);
    final isMovie = category == MediaCategory.movie;
    final types = _entryTypesFor(category);
    return KeyboardSafeFormDialog(
      title: Text(isMovie ? tr('批量添加影片') : tr('批量添加作品')),
      body: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('系列：{0}', [widget.series.title])),
            Text(tr('分类：{0}', [category.label])),
            const SizedBox(height: 8),
            Text(isMovie ? tr('每部影片独立记录时长与观看进度。') : tr('每一季、剧场版或番外独立记录集数/时长与进度。')),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 8),
            ...List.generate(
              rows.length,
              (index) => _buildSeasonBatchRow(
                context,
                rows[index],
                index,
                rows.length,
                setState,
                types: types,
                category: category,
                onTypeChanged: (value) {
                  final row = rows[index];
                  setState(() {
                    _errorMessage = null;
                    row.type = value;
                    if (value == MediaEntryType.season &&
                        row.seasonNumber == null) {
                      row.seasonNumber = _nextSeasonNumber++;
                      if (row.title.text.trim().isEmpty) {
                        row.title.text = tr('第{0}季', [row.seasonNumber]);
                      }
                    }
                  });
                },
                onRemove: () {
                  final removed = rows[index];
                  setState(() {
                    _errorMessage = null;
                    rows.removeAt(index);
                  });
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    removed.dispose();
                  });
                },
              ),
            ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () => setState(() {
                _errorMessage = null;
                rows.add(_createRow());
              }),
              icon: const Icon(Icons.add),
              label: Text(isMovie ? tr('添加影片') : tr('添加作品')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _save, child: Text(tr('保存'))),
      ],
    );
  }

  void _save() {
    if (!formKey.currentState!.validate()) return;
    final result = _seasonBatchDrafts(rows, widget.series);
    if (result == null) {
      setState(() => _errorMessage = tr('名称或编号重复，或进度超过总集数/时长。'));
      return;
    }
    Navigator.pop(context, result);
  }
}

Widget _buildSeasonBatchRow(
  BuildContext context,
  _SeriesBatchRow row,
  int index,
  int rowCount,
  StateSetter setDialogState, {
  required List<MediaEntryType> types,
  required MediaCategory category,
  required ValueChanged<MediaEntryType> onTypeChanged,
  required VoidCallback onRemove,
}) {
  final usesEpisodes = row.type.usesEpisodeProgress;
  return Card(
    key: ValueKey('season-batch-row-$index'),
    margin: const EdgeInsets.symmetric(vertical: 4),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('第 {0} 项', [index + 1]) +
                  '${row.type == MediaEntryType.season && row.seasonNumber != null ? ' · 第${row.seasonNumber}季' : ''}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (rowCount > 1)
                IconButton(
                  tooltip: tr('删除第 {0} 项', [index + 1]),
                  onPressed: onRemove,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
            ],
          ),
          DropdownButtonFormField<MediaEntryType>(
            key: ValueKey('season-batch-type-$index-${row.type.dbValue}'),
            initialValue: row.type,
            decoration: InputDecoration(labelText: tr('类型')),
            items: types
                .map(
                  (value) =>
                      DropdownMenuItem(value: value, child: Text(value.label)),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) onTypeChanged(value);
            },
          ),
          TextFormField(
            key: ValueKey('season-batch-title-$index'),
            controller: row.title,
            decoration: InputDecoration(labelText: tr('名称 *')),
            validator: (value) =>
                value == null || value.trim().isEmpty ? tr('请填写名称') : null,
          ),
          if (usesEpisodes)
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('season-batch-total-$index'),
                    controller: row.total,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('总集数（可空）')),
                    validator: _optionalNonNegativeValidator,
                    onChanged: (value) {
                      if (row.markedCompleted && value.trim().isNotEmpty) {
                        row.completed.text = value.trim();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: ValueKey('season-batch-completed-$index'),
                    controller: row.completed,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('已看集数')),
                    validator: (value) {
                      final base = _requiredNonNegativeValidator(value);
                      if (base != null) return base;
                      final parsedCompleted = int.parse(value!.trim());
                      final parsedTotal = int.tryParse(row.total.text.trim());
                      if (parsedTotal != null &&
                          parsedTotal >= 0 &&
                          parsedCompleted > parsedTotal) {
                        return tr('超过总集数');
                      }
                      return null;
                    },
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('season-batch-duration-$index'),
                    controller: row.duration,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('总时长（分钟，可空）')),
                    validator: _optionalNonNegativeValidator,
                    onChanged: (value) {
                      if (row.markedCompleted && value.trim().isNotEmpty) {
                        row.position.text = value.trim();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: ValueKey('season-batch-position-$index'),
                    controller: row.position,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('已看位置（分钟）')),
                    validator: (value) {
                      final base = _requiredNonNegativeValidator(value);
                      if (base != null) return base;
                      final parsedPos = int.parse(value!.trim());
                      final parsedDur = int.tryParse(row.duration.text.trim());
                      if (parsedDur != null &&
                          parsedDur >= 0 &&
                          parsedPos > parsedDur) {
                        return tr('超过总时长');
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: row.markedCompleted,
            title: Text(tr('本项已看完')),
            onChanged: (value) => setDialogState(() {
              row.markedCompleted = value ?? false;
              if (!row.markedCompleted) return;
              if (usesEpisodes && row.total.text.trim().isNotEmpty) {
                row.completed.text = row.total.text.trim();
              } else if (!usesEpisodes && row.duration.text.trim().isNotEmpty) {
                row.position.text = row.duration.text.trim();
              }
            }),
          ),
        ],
      ),
    ),
  );
}

List<MediaEntryDraft>? _seasonBatchDrafts(
  List<_SeriesBatchRow> rows,
  MediaSeriesEntry series,
) {
  final keys = <String>{};
  final category = MediaCategory.fromDb(series.category);
  final drafts = <MediaEntryDraft>[];
  for (final row in rows) {
    final title = row.title.text.trim();
    final usesEpisodes = row.type.usesEpisodeProgress;
    final seasonNumber = row.type == MediaEntryType.season
        ? row.seasonNumber
        : null;
    final identity = '${row.type.dbValue}|${seasonNumber ?? ''}|$title';
    if (!keys.add(identity)) return null;

    if (usesEpisodes) {
      final total = _optionalInt(row.total.text);
      var completed = int.parse(row.completed.text.trim());
      if (row.markedCompleted && total != null) completed = total;
      if (total != null && completed > total) return null;
      final completedStatus =
          row.markedCompleted ||
          total != null && total > 0 && completed == total;
      drafts.add(
        MediaEntryDraft(
          title: title,
          category: category,
          entryType: row.type,
          seriesId: series.id,
          seasonNumber: seasonNumber,
          watchStatus: completedStatus
              ? MediaWatchStatus.completed
              : completed > 0
              ? MediaWatchStatus.watching
              : MediaWatchStatus.plan,
          totalEpisodes: total,
          completedEpisodes: completed,
        ),
      );
    } else {
      final duration = _optionalInt(
        row.duration.text,
      )?.let((value) => value * 60);
      var position = int.parse(row.position.text.trim()) * 60;
      if (row.markedCompleted && duration != null) position = duration;
      if (duration != null && position > duration) return null;
      final completedStatus =
          row.markedCompleted ||
          duration != null && duration > 0 && position == duration;
      drafts.add(
        MediaEntryDraft(
          title: title,
          category: category,
          entryType: row.type,
          seriesId: series.id,
          watchStatus: completedStatus
              ? MediaWatchStatus.completed
              : position > 0
              ? MediaWatchStatus.watching
              : MediaWatchStatus.plan,
          durationSeconds: duration,
          playbackPositionSeconds: position,
        ),
      );
    }
  }
  return drafts;
}

class _SeriesBatchRow {
  _SeriesBatchRow({
    required this.type,
    required String title,
    this.seasonNumber,
  }) : title = TextEditingController(text: title),
       total = TextEditingController(),
       completed = TextEditingController(text: '0'),
       duration = TextEditingController(),
       position = TextEditingController(text: '0');

  MediaEntryType type;
  int? seasonNumber;
  final TextEditingController title;
  final TextEditingController total;
  final TextEditingController completed;
  final TextEditingController duration;
  final TextEditingController position;
  var markedCompleted = false;

  void dispose() {
    title.dispose();
    total.dispose();
    completed.dispose();
    duration.dispose();
    position.dispose();
  }
}

List<MediaEntryType> _entryTypesFor(MediaCategory category) =>
    category == MediaCategory.movie
    ? const [MediaEntryType.movie, MediaEntryType.documentary]
    : MediaEntryType.values;

MediaEntryType _defaultEntryType(MediaCategory category) =>
    category == MediaCategory.movie
    ? MediaEntryType.movie
    : MediaEntryType.season;

String _mediaEditorError(Object error) {
  if (error is RangeError) return tr('请检查集数或时长进度。');
  if (error is ArgumentError) return tr('请检查填写的内容与类型。');
  return tr('保存失败，请稍后重试。');
}

String? _optionalIntegerValidator(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return int.tryParse(value.trim()) == null ? tr('请输入整数') : null;
}

String? _optionalPositiveIntegerValidator(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final parsed = int.tryParse(value.trim());
  return parsed == null || parsed < 1 ? tr('请输入不小于 1 的整数') : null;
}

String? _optionalNonNegativeValidator(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final parsed = int.tryParse(value.trim());
  return parsed == null || parsed < 0 ? tr('请输入不小于 0 的整数') : null;
}

String? _requiredNonNegativeValidator(String? value) {
  if (value == null || value.trim().isEmpty) return tr('请填写进度');
  return _optionalNonNegativeValidator(value);
}

String? _ratingValidator(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final parsed = double.tryParse(value.trim());
  return parsed == null || parsed < 0 || parsed > 10 ? tr('评分为 0～10') : null;
}

int? _optionalInt(String value) =>
    value.trim().isEmpty ? null : int.parse(value.trim());
double? _optionalDouble(String value) =>
    value.trim().isEmpty ? null : double.parse(value.trim());

extension _Let<T> on T {
  R let<R>(R Function(T value) transform) => transform(this);
}

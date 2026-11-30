import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_skin.dart';
import '../../core/theme/app_theme.dart';
import '../generate/generate_state.dart';
import '../generate/widgets/common.dart'
    show confirmDialog, hintSnack, sharedAxisRoute;
import '../inspiration/tag_library.dart';
import '../inspiration/artist_models.dart';
import '../inspiration/tag_models.dart';
import '../shell/shell_state.dart';
import '../../l10n/l10n.dart';
import 'prompt_asset_data.dart';
import 'prompt_asset_editor_page.dart';

class PromptAssetsPage extends ConsumerStatefulWidget {
  const PromptAssetsPage({super.key});

  @override
  ConsumerState<PromptAssetsPage> createState() => _PromptAssetsPageState();
}

class _PromptAssetsPageState extends ConsumerState<PromptAssetsPage> {
  TagCategory _category = TagCategory.artist;
  String _search = '';
  String _classification = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _migrateLegacyPrompts(),
    );
  }

  Future<void> _migrateLegacyPrompts() async {
    final library = await ref.read(tagLibraryProvider.future);
    if (!mounted) return;
    final legacy = [
      for (final entry in library.of(TagCategory.character))
        if (entry.origin == TagOrigin.local && hasPromptAssetMetadata(entry))
          entry,
    ];
    final notifier = ref.read(tagLibraryProvider.notifier);
    for (final entry in legacy) {
      await notifier.upsert(entry.copyWith(category: TagCategory.promptAssets));
    }
  }

  bool get _isArtist => _category == TagCategory.artist;
  bool get _isPrompt => _category == TagCategory.promptAssets;

  IconData get _categoryIcon =>
      _isArtist ? Icons.palette_outlined : Icons.text_snippet_outlined;

  List<String> _modelBadges(TagEntry entry) {
    final models = entry.models.isNotEmpty
        ? entry.models
        : [if (entry.recipe case final recipe?) recipe.model];
    final labels = <String>[];
    for (final id in normalizeArtistModels(models)) {
      final model = findArtistModel(id);
      final label = model == null
          ? artistModelShort(id)
          : switch (model.group) {
              ArtistModelGroup.naiV5 => 'V5',
              ArtistModelGroup.naiV4 =>
                model.id.startsWith('v4.5-') ? 'V4.5' : 'V4',
              ArtistModelGroup.anima => 'Anima',
              ArtistModelGroup.krea => 'Krea',
            };
      if (!labels.contains(label)) labels.add(label);
    }
    return labels;
  }

  String _groupLabel(BuildContext context, String group) =>
      group == kPromptAssetDefaultCategory
      ? context.l10n.defaultCategory
      : group;

  Future<void> _openEditor([TagEntry? entry]) async {
    await Navigator.of(context).push<void>(
      sharedAxisRoute(PromptAssetEditorPage(category: _category, entry: entry)),
    );
  }

  Future<void> _delete(TagEntry entry) async {
    final ok = await confirmDialog(
      context,
      title: context.l10n.delete,
      message: context.l10n.deletePromptAssetConfirm(entry.name),
      confirmLabel: context.l10n.delete,
    );
    if (!ok || !mounted) return;
    await ref.read(tagLibraryProvider.notifier).remove(entry.id);
    if (mounted) {
      hintSnack(context, context.l10n.promptAssetDeleted);
    }
  }

  Future<void> _toggleFavorite(TagEntry entry) async {
    final meta = PromptAssetMeta.fromEntry(entry);
    final updated = entry.copyWith(
      extra: PromptAssetMeta(
        author: meta.author,
        source: meta.source,
        positiveRaw: meta.positiveRaw,
        negativeRaw: meta.negativeRaw,
        tags: meta.selectedTags,
        isFavorite: !meta.isFavorite,
      ).mergeInto(entry.extra),
    );
    await ref.read(tagLibraryProvider.notifier).upsert(updated);
  }

  void _useInGeneration(TagEntry entry) {
    final notifier = ref.read(generateProvider.notifier);
    if (_isPrompt) {
      notifier.selectPromptAsset(entry);
    } else {
      notifier.addEntrySections([entry]);
    }
    ref.read(shellIndexProvider.notifier).select(kTabCreate);
    hintSnack(
      context,
      context.l10n.promptAssetAdded,
      icon: Icons.check_circle_outline,
    );
  }

  Widget _thumbnail(TagEntry entry) {
    final source = entry.previewUrl;
    final modelBadges = _modelBadges(entry);
    final child = source == null || source.isEmpty
        ? Center(
            child: Icon(_categoryIcon, color: context.scheme.outline, size: 28),
          )
        : source.startsWith('http')
        ? Image.network(
            source,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: context.scheme.outline,
              ),
            ),
          )
        : Image.file(
            File(source),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: context.scheme.outline,
              ),
            ),
          );
    return ClipRRect(
      key: const ValueKey('prompt-asset-thumbnail-clip'),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        key: const ValueKey('prompt-asset-thumbnail'),
        aspectRatio: 5 / 3,
        child: ColoredBox(
          color: context.scheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (modelBadges.isNotEmpty)
                Positioned(
                  top: 8,
                  left: 8,
                  right: 8,
                  child: Wrap(
                    key: const ValueKey('prompt-asset-model-markers'),
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final label in modelBadges)
                        Container(
                          key: ValueKey('prompt-asset-model-marker-$label'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .62),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _assetCard(TagEntry entry) {
    final scheme = context.scheme;
    final author = promptAssetAuthor(entry);
    final source = promptAssetSource(entry);
    final tags = promptAssetTags(entry);
    final displayTags = tags.isEmpty
        ? const [kPromptAssetDefaultCategory]
        : tags;
    return Card(
      key: ValueKey('prompt-asset-card-${entry.id}'),
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .72)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openEditor(entry),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  const detailsGap = 12.0;
                  final availableWidth = constraints.maxWidth - detailsGap;
                  final minimumDetailsWidth =
                      (context.texts.titleSmall?.fontSize ?? 14) * 8 + 4;
                  final preferredThumbnailWidth = availableWidth * 0.60;
                  final thumbnailWidth =
                      preferredThumbnailWidth <=
                          availableWidth - minimumDetailsWidth
                      ? preferredThumbnailWidth
                      : (availableWidth - minimumDetailsWidth)
                            .clamp(0.0, availableWidth)
                            .toDouble();
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: thumbnailWidth, child: _thumbnail(entry)),
                      const SizedBox(width: detailsGap),
                      Expanded(
                        child: Column(
                          key: ValueKey('prompt-asset-details-${entry.id}'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.texts.titleSmall!.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (author.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  Text(
                                    '${context.l10n.author}:',
                                    style: context.texts.bodySmall!.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      author,
                                      textAlign: TextAlign.end,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.texts.bodySmall!.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (source.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Text(
                                    '${context.l10n.source}:',
                                    style: context.texts.bodySmall!.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      source,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.texts.bodySmall!.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final tag in displayTags)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: scheme.secondaryContainer,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 3,
                                      ),
                                      child: Text(
                                        _groupLabel(context, tag),
                                        style: context.texts.labelSmall!
                                            .copyWith(
                                              color:
                                                  scheme.onSecondaryContainer,
                                            ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              Text(
                entry.positive,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.texts.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _useInGeneration(entry),
                      icon: Transform.translate(
                        offset: const Offset(0, -1.5),
                        transformHitTests: false,
                        child: const Icon(
                          Icons.add_to_photos_outlined,
                          size: 24,
                        ),
                      ),
                      label: Text(context.l10n.useInGeneration),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(left: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                  ),
                  if (_isArtist)
                    IconButton(
                      key: ValueKey('prompt-asset-favorite-${entry.id}'),
                      tooltip: promptAssetIsFavorite(entry)
                          ? context.l10n.unfavorite
                          : context.l10n.favoriteAction,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      onPressed: () => _toggleFavorite(entry),
                      icon: Transform.translate(
                        offset: const Offset(0, -1.5),
                        transformHitTests: false,
                        child: Icon(
                          promptAssetIsFavorite(entry)
                              ? Icons.star
                              : Icons.star_border,
                          color: promptAssetIsFavorite(entry)
                              ? Colors.amber
                              : null,
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: context.l10n.editPromptAsset,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    onPressed: () => _openEditor(entry),
                    icon: Transform.translate(
                      offset: const Offset(0, -1.5),
                      transformHitTests: false,
                      child: const Icon(Icons.edit_outlined),
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.delete,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    onPressed: () => _delete(entry),
                    icon: Transform.translate(
                      offset: const Offset(0, -1.5),
                      transformHitTests: false,
                      child: Icon(Icons.delete_outline, color: scheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library =
        ref.watch(tagLibraryProvider).value ?? const TagLibraryState();
    final allEntries = [
      for (final entry in library.of(_category))
        if (entry.origin == TagOrigin.local) entry,
    ];
    final groupTags = promptAssetGroupTags(allEntries);
    final query = _search.trim().toLowerCase();
    final filtered =
        [
          for (final entry in allEntries)
            if ((_classification.isEmpty ||
                    promptAssetTags(entry).contains(_classification)) &&
                (query.isEmpty ||
                    entry.name.toLowerCase().contains(query) ||
                    promptAssetAuthor(entry).toLowerCase().contains(query) ||
                    promptAssetSource(entry).toLowerCase().contains(query) ||
                    promptAssetTags(entry)
                        .any((tag) => tag.toLowerCase().contains(query)) ||
                    entry.positive.toLowerCase().contains(query) ||
                    entry.negative.toLowerCase().contains(query)))
              entry,
        ]..sort((a, b) {
          final aFavorite = promptAssetIsFavorite(a);
          final bFavorite = promptAssetIsFavorite(b);
          if (aFavorite != bFavorite) return aFavorite ? -1 : 1;
          return b.createdAt.compareTo(a.createdAt);
        });

    return Scaffold(
      appBar: AppBar(title: null, toolbarHeight: 48),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Column(
              children: [
                Row(
                  key: const ValueKey('prompt-asset-category-row'),
                  children: [
                    Expanded(
                      child: SegmentedButton<TagCategory>(
                        segments: [
                          ButtonSegment(
                            value: TagCategory.artist,
                            icon: const Icon(Icons.palette_outlined),
                            label: Text(context.l10n.artistStrings),
                          ),
                          ButtonSegment(
                            value: TagCategory.promptAssets,
                            icon: const Icon(Icons.text_snippet_outlined),
                            label: Text(context.l10n.prompt),
                          ),
                        ],
                        selected: {_category},
                        onSelectionChanged: (selected) {
                          setState(() {
                            _category = selected.first;
                            _classification = '';
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      key: const ValueKey('prompt-asset-add-button'),
                      tooltip: _isArtist
                          ? context.l10n.addArtistString
                          : context.l10n.addCharacterAsset,
                      onPressed: _openEditor,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (value) => setState(() => _search = value),
                  decoration: InputDecoration(
                    hintText: context.l10n.searchPromptAssets,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: context.l10n.clear,
                            onPressed: () => setState(() => _search = ''),
                            icon: const Icon(Icons.close),
                          ),
                    filled: true,
                    fillColor: context.pageControlFill,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (groupTags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: FilterChip(
                            label: Text(context.l10n.all),
                            selected: _classification.isEmpty,
                            onSelected: (_) =>
                                setState(() => _classification = ''),
                            showCheckmark: false,
                          ),
                        ),
                        for (final group in groupTags)
                          Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: FilterChip(
                              label: Text(_groupLabel(context, group)),
                              selected: _classification == group,
                              onSelected: (_) => setState(
                                () => _classification = _classification == group
                                    ? ''
                                    : group,
                              ),
                              showCheckmark: false,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? _emptyState()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, index) => _assetCard(filtered[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    final scheme = context.scheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_categoryIcon, size: 48, color: scheme.outlineVariant),
            const SizedBox(height: 12),
            Text(
              context.l10n.noPromptAssets,
              style: context.texts.titleSmall!.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _search.isEmpty && _classification.isEmpty
                  ? context.l10n.promptAssetsEmptyHint
                  : context.l10n.promptAssetsNoMatch,
              textAlign: TextAlign.center,
              style: context.texts.bodySmall!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (_search.isEmpty && _classification.isEmpty) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _openEditor,
                icon: const Icon(Icons.add),
                label: Text(
                  _isArtist
                      ? context.l10n.addArtistString
                      : context.l10n.addCharacterAsset,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

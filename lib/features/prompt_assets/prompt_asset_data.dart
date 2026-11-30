import '../inspiration/tag_models.dart';

/// Namespaced metadata for the focused artist-string/prompt library.
/// Unknown TagEntry.extra fields are preserved by Plana's backup codec, so this
/// stays forward-compatible with the existing local inspiration library.
const kPromptAssetMetaKey = 'planaPromptAsset';
const kPromptAssetDefaultCategory = 'default';

bool hasPromptAssetMetadata(TagEntry entry) =>
    entry.extra[kPromptAssetMetaKey] is Map;

List<String> _normalizePromptAssetTags(Iterable<String> tags) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in tags) {
    final tag = raw.trim();
    if (tag.isNotEmpty && seen.add(tag.toLowerCase())) result.add(tag);
  }
  return result;
}

class PromptAssetMeta {
  const PromptAssetMeta({
    this.author = '',
    this.source = '',
    this.positiveRaw = '',
    this.negativeRaw = '',
    String category = kPromptAssetDefaultCategory,
    this.tags,
    this.isFavorite = false,
  }) : _legacyCategory = category;

  final String author;
  final String source;
  final String positiveRaw;
  final String negativeRaw;
  final bool isFavorite;
  final String _legacyCategory;

  /// `null` means the entry uses the legacy single-category field. An empty
  /// list is meaningful and represents an explicitly untagged new-format item.
  final List<String>? tags;

  List<String> get selectedTags => _normalizePromptAssetTags(
    tags ??
        (_legacyCategory.trim().isNotEmpty &&
                _legacyCategory.trim() != kPromptAssetDefaultCategory
            ? [_legacyCategory]
            : const <String>[]),
  );

  /// Compatibility accessor for older UI and backup consumers.
  String get category =>
      selectedTags.isEmpty ? kPromptAssetDefaultCategory : selectedTags.first;

  factory PromptAssetMeta.fromEntry(TagEntry? entry) {
    final raw = entry?.extra[kPromptAssetMetaKey];
    if (raw is! Map) return const PromptAssetMeta();
    final rawTags = raw['tags'];
    return PromptAssetMeta(
      author: raw['author'] is String ? raw['author'] as String : '',
      source: raw['source'] is String ? raw['source'] as String : '',
      positiveRaw: raw['positiveRaw'] is String
          ? raw['positiveRaw'] as String
          : '',
      negativeRaw: raw['negativeRaw'] is String
          ? raw['negativeRaw'] as String
          : '',
      category:
          raw['category'] is String &&
              (raw['category'] as String).trim().isNotEmpty
          ? raw['category'] as String
          : kPromptAssetDefaultCategory,
      tags: rawTags is List ? rawTags.whereType<String>().toList() : null,
      isFavorite: raw['favorite'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    final tags = selectedTags;
    return {
      'author': author.trim(),
      'source': source.trim(),
      if (positiveRaw.isNotEmpty) 'positiveRaw': positiveRaw,
      if (negativeRaw.isNotEmpty) 'negativeRaw': negativeRaw,
      // Keep the first tag in the historical field for older app versions.
      'category': tags.isEmpty ? kPromptAssetDefaultCategory : tags.first,
      'tags': tags,
      if (isFavorite) 'favorite': true,
    };
  }

  Map<String, dynamic> mergeInto(Map<String, dynamic> extra) => {
    ...extra,
    kPromptAssetMetaKey: toJson(),
  };
}

String promptAssetAuthor(TagEntry entry) =>
    PromptAssetMeta.fromEntry(entry).author;

String promptAssetSource(TagEntry entry) =>
    PromptAssetMeta.fromEntry(entry).source;

bool promptAssetIsFavorite(TagEntry entry) =>
    PromptAssetMeta.fromEntry(entry).isFavorite;

String promptAssetCategory(TagEntry entry) =>
    PromptAssetMeta.fromEntry(entry).category;

List<String> promptAssetTags(TagEntry entry) =>
    PromptAssetMeta.fromEntry(entry).selectedTags;

/// Tags already used by local prompt assets, shown as reusable suggestions.
List<String> promptAssetGroupTags(Iterable<TagEntry> entries) {
  final values = <String>{};
  for (final entry in entries) {
    values.addAll(promptAssetTags(entry));
  }
  return values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

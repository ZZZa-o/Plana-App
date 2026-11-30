import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/net/backend_client.dart';
import '../../core/theme/app_skin.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/image_pick.dart';
import '../generate/widgets/common.dart' show hintSnack, sharedAxisResultRoute;
import '../editor/editor_models.dart' show outputOf;
import '../editor/editor_page.dart';
import '../inspiration/tag_library.dart';
import '../inspiration/tag_models.dart';
import '../inspiration/tag_preview_gen.dart';
import '../../l10n/l10n.dart';
import 'prompt_asset_data.dart';

class PromptAssetEditorPage extends ConsumerStatefulWidget {
  const PromptAssetEditorPage({
    super.key,
    required this.category,
    this.entry,
    this.initialName,
    this.initialPositive,
    this.initialNegative,
    this.initialPositiveRaw = '',
    this.initialNegativeRaw = '',
    this.initialPreviewBytes,
    this.initialRecipe,
    this.onSaved,
  });

  final TagCategory category;
  final TagEntry? entry;
  final String? initialName;
  final String? initialPositive;
  final String? initialNegative;
  final String initialPositiveRaw;
  final String initialNegativeRaw;
  final Uint8List? initialPreviewBytes;
  final StyleRecipe? initialRecipe;
  final ValueChanged<TagEntry>? onSaved;

  @override
  ConsumerState<PromptAssetEditorPage> createState() =>
      _PromptAssetEditorPageState();
}

class _PreviewDraft {
  _PreviewDraft({this.reference, this.bytes});

  String? reference;
  Uint8List? bytes;
}

class _PromptAssetEditorPageState extends ConsumerState<PromptAssetEditorPage> {
  static const _maxPreviews = 4;
  static const _previewAspectRatio = 16 / 9;

  late final TextEditingController _name = TextEditingController(
    text: widget.entry?.name ?? widget.initialName ?? '',
  );
  late final TextEditingController _author = TextEditingController(
    text: PromptAssetMeta.fromEntry(widget.entry).author,
  );
  final FocusNode _authorFocus = FocusNode();
  late final TextEditingController _source = TextEditingController(
    text: PromptAssetMeta.fromEntry(widget.entry).source,
  );
  late final TextEditingController _positive = TextEditingController(
    text: widget.entry?.positive ?? widget.initialPositive ?? '',
  );
  late final TextEditingController _negative = TextEditingController(
    text: widget.entry?.negative ?? widget.initialNegative ?? '',
  );
  String _positiveRaw = '';
  String _negativeRaw = '';
  StyleRecipe? _recipe;
  late final List<String> _selectedTags = List.of(
    PromptAssetMeta.fromEntry(widget.entry).selectedTags,
  );
  late final List<_PreviewDraft> _previews = [
    if (widget.entry != null)
      for (final path in widget.entry!.previews.take(_maxPreviews))
        _PreviewDraft(reference: path)
    else if (widget.initialPreviewBytes case final bytes?)
      _PreviewDraft(bytes: bytes),
  ];
  bool _saving = false;
  bool _generating = false;
  bool _validationVisible = false;
  (int, int)? _generationProgress;

  bool get _isArtist => widget.category == TagCategory.artist;
  bool get _isPrompt => widget.category == TagCategory.promptAssets;

  @override
  void initState() {
    super.initState();
    final meta = PromptAssetMeta.fromEntry(widget.entry);
    _positiveRaw = widget.initialPositiveRaw.isNotEmpty
        ? widget.initialPositiveRaw
        : meta.positiveRaw;
    _negativeRaw = widget.initialNegativeRaw.isNotEmpty
        ? widget.initialNegativeRaw
        : meta.negativeRaw;
    _recipe = widget.initialRecipe ?? widget.entry?.recipe;
  }

  @override
  void dispose() {
    _name.dispose();
    _author.dispose();
    _authorFocus.dispose();
    _source.dispose();
    _positive.dispose();
    _negative.dispose();
    super.dispose();
  }

  List<String> _availableGroupTags(List<TagEntry> entries) =>
      promptAssetGroupTags(
        entries.where((entry) => entry.origin == TagOrigin.local),
      );

  List<String> _availableAuthors(List<TagEntry> entries) {
    final authors = <String, String>{};
    for (final entry in entries) {
      if (entry.origin != TagOrigin.local) continue;
      final author = promptAssetAuthor(entry).trim();
      if (author.isNotEmpty) {
        authors.putIfAbsent(author.toLowerCase(), () => author);
      }
    }
    return authors.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> _manageTags(List<String> availableTags) async {
    final selected = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PromptAssetTagPickerSheet(
        availableTags: availableTags,
        selectedTags: _selectedTags,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _selectedTags
        ..clear()
        ..addAll(selected);
    });
  }

  void _removeTag(String tag) {
    setState(() => _selectedTags.remove(tag));
  }

  Future<void> _copyPrompt(TextEditingController controller) async {
    final text = controller.text;
    if (text.trim().isEmpty) {
      hintSnack(
        context,
        context.l10n.enterPromptFirst,
        icon: Icons.info_outline,
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      hintSnack(context, context.l10n.promptCopied, icon: Icons.copy);
    }
  }

  Future<void> _editWithPlana(
    TextEditingController controller, {
    required bool positiveSide,
  }) async {
    final raw = positiveSide ? _positiveRaw : _negativeRaw;
    final text = raw.isNotEmpty ? raw : controller.text;
    final result = await Navigator.of(context).push<(String, String)>(
      sharedAxisResultRoute<(String, String)>(
        EditorPage(
          positive: positiveSide,
          standalone: true,
          initialPositive: positiveSide ? text : '',
          initialNegative: positiveSide ? '' : text,
        ),
      ),
    );
    if (!mounted || result == null) return;
    final nextRaw = positiveSide ? result.$1 : result.$2;
    final next = outputOf(nextRaw).trim();
    setState(() {
      if (positiveSide) {
        _positiveRaw = nextRaw;
      } else {
        _negativeRaw = nextRaw;
      }
      controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  Future<void> _selectImages() async {
    if (_previews.length >= _maxPreviews) {
      hintSnack(context, context.l10n.promptAssetPreviewLimit(_maxPreviews));
      return;
    }
    final files = await pickImageFiles(context);
    if (!mounted || files.isEmpty) return;
    final room = _maxPreviews - _previews.length;
    setState(() {
      for (final file in files.take(room)) {
        _previews.add(_PreviewDraft(bytes: file.bytes));
      }
    });
    if (files.length > room && mounted) {
      hintSnack(context, context.l10n.promptAssetPreviewLimit(_maxPreviews));
    }
  }

  Future<void> _generatePreview() async {
    if (_positive.text.trim().isEmpty) {
      hintSnack(
        context,
        context.l10n.enterPromptFirst,
        icon: Icons.error_outline,
      );
      return;
    }
    if (_previews.length >= _maxPreviews) {
      hintSnack(context, context.l10n.promptAssetPreviewLimit(_maxPreviews));
      return;
    }
    if (_generating) return;
    final slot = _previews.length;
    setState(() {
      _generating = true;
      _generationProgress = null;
    });
    try {
      final bytes = await generateTagPreview(
        ref,
        cat: widget.category,
        positive: _positive.text,
        slot: slot,
        onStep: (step, total) {
          if (mounted) setState(() => _generationProgress = (step, total));
        },
      );
      if (mounted) setState(() => _previews.add(_PreviewDraft(bytes: bytes)));
    } catch (error) {
      if (mounted) {
        final message = error is BackendException ? error.message : '$error';
        hintSnack(context, message, icon: Icons.error_outline);
      }
    } finally {
      if (mounted) {
        setState(() {
          _generating = false;
          _generationProgress = null;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _generating) return;
    final name = _name.text.trim();
    final positive = _positive.text.trim();
    if (name.isEmpty || positive.isEmpty) {
      setState(() => _validationVisible = true);
      hintSnack(
        context,
        name.isEmpty
            ? context.l10n.enterNameFirst
            : context.l10n.enterPromptFirst,
        icon: Icons.error_outline,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(tagLibraryProvider.future);
      final entry = widget.entry;
      final id = entry?.id ?? TagLibrary.newId(widget.category);
      final paths = <String>[];
      for (var i = 0; i < _previews.length; i++) {
        final slot = _previews[i];
        if (slot.bytes case final bytes?) {
          paths.add(await TagLibrary.savePreviewBytes(id, i, bytes));
        } else if (slot.reference case final path? when path.isNotEmpty) {
          paths.add(path);
        }
      }
      final oldExtra = entry?.extra ?? const <String, dynamic>{};
      final extra = PromptAssetMeta(
        author: _author.text,
        source: _source.text,
        positiveRaw:
            _positiveRaw.isNotEmpty && outputOf(_positiveRaw).trim() == positive
            ? _positiveRaw
            : '',
        negativeRaw:
            _negativeRaw.isNotEmpty &&
                outputOf(_negativeRaw).trim() == _negative.text.trim()
            ? _negativeRaw
            : '',
        tags: _selectedTags,
        isFavorite: PromptAssetMeta.fromEntry(entry).isFavorite,
      ).mergeInto(oldExtra);
      final savedEntry = TagEntry(
        id: id,
        category: widget.category,
        name: name,
        positive: positive,
        negative: _isPrompt ? '' : _negative.text.trim(),
        aliases: entry?.aliases ?? const [],
        tags: entry?.tags ?? const [],
        models: widget.initialRecipe == null
            ? entry?.models ?? const []
            : [widget.initialRecipe!.model],
        origin: TagOrigin.local,
        previews: paths,
        createdAt: entry?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
        createdBy: entry?.createdBy,
        recipe: _recipe,
        extra: extra,
      );
      await ref.read(tagLibraryProvider.notifier).upsert(savedEntry);
      if (!mounted) return;
      widget.onSaved?.call(savedEntry);
      Navigator.of(context).pop(true);
      hintSnack(
        context,
        context.l10n.promptAssetSaved,
        icon: Icons.check_circle_outline,
      );
    } catch (error) {
      if (mounted) {
        hintSnack(context, '$error', icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String hint, {bool invalid = false}) {
    final scheme = context.scheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: invalid ? scheme.error : scheme.outlineVariant,
      ),
    );
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: context.pageControlFill,
      isDense: true,
      contentPadding: const EdgeInsets.all(4),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: context.texts.labelLarge!.copyWith(fontWeight: FontWeight.w600),
    ),
  );

  Widget _textField({
    required String label,
    required TextEditingController controller,
    required String hint,
    int minLines = 1,
    int maxLines = 1,
    bool invalid = false,
    TextInputType? keyboardType,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(label),
      TextField(
        controller: controller,
        minLines: minLines,
        maxLines: maxLines,
        keyboardType: keyboardType,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) {
          if (_validationVisible) setState(() {});
        },
        decoration: _decoration(hint, invalid: invalid),
      ),
    ],
  );

  Widget _promptField({
    Key? fieldKey,
    required String label,
    required TextEditingController controller,
    required String hint,
    required int minLines,
    required int maxLines,
    bool invalid = false,
    required bool positiveSide,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: context.texts.labelLarge!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: context.l10n.copyPrompt,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            padding: EdgeInsets.zero,
            onPressed: () => _copyPrompt(controller),
            icon: const Icon(Icons.copy_outlined, size: 19),
          ),
        ],
      ),
      const SizedBox(height: 6),
      GestureDetector(
        onDoubleTap: () =>
            _editWithPlana(controller, positiveSide: positiveSide),
        child: TextField(
          key: fieldKey,
          controller: controller,
          minLines: minLines,
          maxLines: maxLines,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (positiveSide) {
              _positiveRaw = '';
            } else {
              _negativeRaw = '';
            }
            if (_validationVisible) setState(() {});
          },
          style: mono(context, size: 12.5).copyWith(height: 1.55),
          decoration: _decoration(hint, invalid: invalid),
        ),
      ),
    ],
  );

  Widget _authorField(List<String> availableAuthors) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(context.l10n.author),
      RawAutocomplete<String>(
        textEditingController: _author,
        focusNode: _authorFocus,
        displayStringForOption: (option) => option,
        optionsBuilder: (value) {
          final query = value.text.trim().toLowerCase();
          if (query.isEmpty) return const Iterable<String>.empty();
          return availableAuthors.where(
            (author) =>
                author.toLowerCase().startsWith(query) &&
                author.toLowerCase() != query,
          );
        },
        onSelected: (_) => _authorFocus.unfocus(),
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextField(
              key: const ValueKey('prompt-asset-author-field'),
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.none,
              onSubmitted: (_) => onSubmitted(),
              decoration: _decoration(context.l10n.authorOptionalHint),
            ),
        optionsViewBuilder: (context, onSelected, options) {
          final query = _author.text.trim();
          final scheme = context.scheme;
          return Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 6,
              color: scheme.surface,
              shadowColor: Colors.black.withValues(alpha: .14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  shrinkWrap: true,
                  itemCount: options.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: scheme.outlineVariant.withValues(alpha: .55),
                  ),
                  itemBuilder: (context, index) {
                    final option = options.elementAt(index);
                    final prefixLength = query.length < option.length
                        ? query.length
                        : option.length;
                    return InkWell(
                      key: ValueKey('prompt-asset-author-suggestion-$option'),
                      onTap: () => onSelected(option),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: RichText(
                          text: TextSpan(
                            style: context.texts.bodyMedium,
                            children: [
                              TextSpan(
                                text: option.substring(0, prefixLength),
                                style: TextStyle(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(text: option.substring(prefixLength)),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    ],
  );

  Widget _sourceField() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.source,
              style: context.texts.labelLarge!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('prompt-asset-copy-source'),
            tooltip: context.l10n.copy,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            padding: EdgeInsets.zero,
            onPressed: _copySource,
            icon: const Icon(Icons.copy_outlined, size: 19),
          ),
        ],
      ),
      const SizedBox(height: 6),
      TextField(
        key: const ValueKey('prompt-asset-source-field'),
        controller: _source,
        minLines: 1,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.none,
        decoration: _decoration(context.l10n.sourceOptionalHint),
      ),
    ],
  );

  Future<void> _copySource() async {
    final text = _source.text;
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      hintSnack(context, context.l10n.copied, icon: Icons.copy);
    }
  }

  Widget _previewImage(_PreviewDraft slot) {
    final bytes = slot.bytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.contain,
        errorBuilder: _imageError,
      );
    }
    final source = slot.reference;
    if (source == null || source.isEmpty) return _emptyPreview();
    if (source.startsWith('http')) {
      return Image.network(
        source,
        fit: BoxFit.contain,
        errorBuilder: _imageError,
      );
    }
    return Image.file(
      File(source),
      fit: BoxFit.contain,
      errorBuilder: _imageError,
    );
  }

  Widget _imageError(BuildContext _, Object error, StackTrace? stack) =>
      _emptyPreview();

  Widget _emptyPreview() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.image_outlined, color: context.scheme.outline, size: 22),
        const SizedBox(height: 4),
        Text(
          context.l10n.noPreview,
          style: context.texts.labelSmall!.copyWith(
            color: context.scheme.outline,
          ),
        ),
      ],
    ),
  );

  Widget _previewTile(
    _PreviewDraft slot,
    int index, {
    required double width,
    required double height,
  }) {
    return SizedBox(
      key: ValueKey('prompt-asset-preview-$index'),
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: context.scheme.surfaceContainerHighest,
              child: _previewImage(slot),
            ),
            Positioned(
              top: 3,
              right: 3,
              child: Material(
                color: Colors.black.withValues(alpha: .58),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _generating
                      ? null
                      : () => setState(() => _previews.removeAt(index)),
                  child: const Padding(
                    padding: EdgeInsets.all(5),
                    child: Icon(Icons.close, color: Colors.white, size: 15),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyPreviewTile({required double width, required double height}) =>
      SizedBox(
        key: const ValueKey('prompt-asset-preview-empty'),
        width: width,
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.scheme.surface,
              border: Border.all(color: context.scheme.outlineVariant),
            ),
            child: _emptyPreview(),
          ),
        ),
      );

  Widget _previewProgressTile({required double width, required double height}) {
    final progress = _generationProgress;
    return SizedBox(
      key: const ValueKey('prompt-asset-preview-progress'),
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.scheme.primaryContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  value: progress == null || progress.$2 <= 0
                      ? null
                      : (progress.$1 / progress.$2).clamp(0.0, 1.0),
                ),
              ),
              if (progress != null) ...[
                const SizedBox(height: 5),
                Text(
                  '${progress.$1}/${progress.$2}',
                  style: context.texts.labelSmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewCard() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.pageControlFill,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: context.scheme.outlineVariant),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final previewWidth = constraints.maxWidth;
        final previewHeight = previewWidth / _previewAspectRatio;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.previewImages,
                    style: context.texts.titleSmall!.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${_previews.length}/$_maxPreviews',
                  style: context.texts.labelMedium!.copyWith(
                    color: context.scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _previews.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _previewTile(
                    _previews[i],
                    i,
                    width: previewWidth,
                    height: previewHeight,
                  ),
                ],
                if (_generating) ...[
                  if (_previews.isNotEmpty) const SizedBox(height: 10),
                  _previewProgressTile(
                    width: previewWidth,
                    height: previewHeight,
                  ),
                ],
                if (_previews.isEmpty && !_generating)
                  _emptyPreviewTile(width: previewWidth, height: previewHeight),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              key: const ValueKey('prompt-asset-preview-actions'),
              children: [
                Expanded(
                  flex: 1,
                  child: OutlinedButton.icon(
                    key: const ValueKey('prompt-asset-select-images'),
                    onPressed: _generating || _saving ? null : _selectImages,
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 18,
                    ),
                    label: Text(context.l10n.selectImages),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: FilledButton.icon(
                    key: const ValueKey('prompt-asset-generate-preview'),
                    onPressed:
                        _generating ||
                            _saving ||
                            _previews.length >= _maxPreviews
                        ? null
                        : _generatePreview,
                    icon: _generating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text(
                      _generating
                          ? context.l10n.generating
                          : context.l10n.generatePreviewWithCost,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(tagLibraryProvider).value;
    final groupTags = _availableGroupTags(
      library?.of(widget.category) ?? const <TagEntry>[],
    );
    final authors = _availableAuthors(library?.entries ?? const <TagEntry>[]);
    final title = widget.entry == null
        ? (_isArtist
              ? context.l10n.addArtistString
              : context.l10n.addCharacterAsset)
        : null;
    final promptInvalid = _validationVisible && _positive.text.trim().isEmpty;
    return Scaffold(
      appBar: AppBar(title: title == null ? null : Text(title)),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _previewCard(),
                const SizedBox(height: 18),
                Row(
                  key: const ValueKey('prompt-asset-name-author-row'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _textField(
                        label: context.l10n.name,
                        controller: _name,
                        hint: context.l10n.enterNameHint,
                        invalid:
                            _validationVisible && _name.text.trim().isEmpty,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _authorField(authors)),
                  ],
                ),
                const SizedBox(height: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label(context.l10n.tagLabel),
                    InkWell(
                      key: const ValueKey('prompt-asset-tag-box'),
                      onTap: () => _manageTags(groupTags),
                      borderRadius: BorderRadius.circular(12),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.pageControlFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: context.scheme.outlineVariant,
                          ),
                        ),
                        child: Padding(
                          key: const ValueKey(
                            'prompt-asset-selected-tags-padding',
                          ),
                          padding: const EdgeInsets.all(2),
                          child: SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              spacing: 7,
                              runSpacing: 5,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (_selectedTags.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      context.l10n.selectPromptAssetTags,
                                      style: context.texts.bodyMedium!.copyWith(
                                        color: context.scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                for (final tag in _selectedTags)
                                  InputChip(
                                    label: Text(tag),
                                    onDeleted: () => _removeTag(tag),
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.all(1),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _promptField(
                  fieldKey: ValueKey(
                    _isPrompt
                        ? 'prompt-asset-prompt-field'
                        : 'prompt-asset-positive-field',
                  ),
                  label: _isPrompt
                      ? context.l10n.prompt
                      : context.l10n.promptPositiveTitle,
                  controller: _positive,
                  hint: _isPrompt
                      ? context.l10n.enterPromptFirst
                      : context.l10n.exampleArtists,
                  minLines: 5,
                  maxLines: 9,
                  invalid: promptInvalid,
                  positiveSide: true,
                ),
                if (!_isPrompt) ...[
                  const SizedBox(height: 14),
                  _promptField(
                    fieldKey: const ValueKey('prompt-asset-negative-field'),
                    label: context.l10n.promptNegativeTitle,
                    controller: _negative,
                    hint: context.l10n.exampleNegative,
                    minLines: 3,
                    maxLines: 6,
                    positiveSide: false,
                  ),
                ],
                const SizedBox(height: 16),
                _sourceField(),
              ],
            ),
          ),
          Docked(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving || _generating
                            ? null
                            : () => Navigator.of(context).pop(false),
                        child: Text(context.l10n.cancel),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving || _generating ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(context.l10n.confirm),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PromptAssetTagPickerSheet extends StatefulWidget {
  const _PromptAssetTagPickerSheet({
    required this.availableTags,
    required this.selectedTags,
  });

  final List<String> availableTags;
  final List<String> selectedTags;

  @override
  State<_PromptAssetTagPickerSheet> createState() =>
      _PromptAssetTagPickerSheetState();
}

class _PromptAssetTagPickerSheetState
    extends State<_PromptAssetTagPickerSheet> {
  late final List<String> _availableTags = {
    ...widget.availableTags,
    ...widget.selectedTags,
  }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  late final List<String> _selectedTags = [...widget.selectedTags];
  final _search = TextEditingController();
  final _newTag = TextEditingController();
  String _query = '';

  List<String> get _matches {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _availableTags;
    return [
      for (final tag in _availableTags)
        if (tag.toLowerCase().contains(query)) tag,
    ];
  }

  @override
  void dispose() {
    _search.dispose();
    _newTag.dispose();
    super.dispose();
  }

  void _toggle(String tag, bool selected) {
    setState(() {
      if (selected) {
        if (!_selectedTags.contains(tag)) _selectedTags.add(tag);
      } else {
        _selectedTags.remove(tag);
      }
    });
  }

  void _createAndSelectTag() {
    final value = _newTag.text.trim();
    if (value.isEmpty) return;
    final existing = _availableTags.cast<String?>().firstWhere(
      (tag) => tag!.toLowerCase() == value.toLowerCase(),
      orElse: () => null,
    );
    final tag = existing ?? value;
    setState(() {
      if (existing == null) _availableTags.add(tag);
      if (!_selectedTags.contains(tag)) _selectedTags.add(tag);
      _newTag.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * .82),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.sell_outlined, color: scheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.selectPromptAssetTags,
                        style: context.texts.titleMedium!.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context.l10n.close,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                TextField(
                  key: const ValueKey('prompt-asset-tag-search'),
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: context.l10n.searchAssetTags,
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: context.pageControlFill,
                    isDense: true,
                    contentPadding: const EdgeInsets.all(4),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  context.l10n.existingPromptAssetTags,
                  style: context.texts.labelLarge!.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 7),
                if (_matches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      context.l10n.noTags,
                      style: context.texts.bodySmall!.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final tag in _matches)
                        FilterChip(
                          key: ValueKey('prompt-asset-tag-choice-$tag'),
                          label: Text(tag),
                          selected: _selectedTags.contains(tag),
                          onSelected: (selected) => _toggle(tag, selected),
                        ),
                    ],
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('prompt-asset-create-tag'),
                        controller: _newTag,
                        textCapitalization: TextCapitalization.none,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _createAndSelectTag(),
                        decoration: InputDecoration(
                          hintText: context.l10n.tagNameHint,
                          filled: true,
                          fillColor: context.pageControlFill,
                          isDense: true,
                          contentPadding: const EdgeInsets.all(4),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      key: const ValueKey('prompt-asset-add-tag'),
                      onPressed: _createAndSelectTag,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(context.l10n.addTag),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton(
                  key: const ValueKey('prompt-asset-tags-done'),
                  onPressed: () =>
                      Navigator.of(context).pop(List.of(_selectedTags)),
                  child: Text(context.l10n.done),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

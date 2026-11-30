import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_skin.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/l10n.dart';
import '../../inspiration/tag_library.dart';
import '../../inspiration/tag_models.dart';
import '../../prompt_assets/prompt_asset_editor_page.dart';
import '../../shell/shell_state.dart';
import '../canvas_state.dart';
import '../generate_state.dart';
import 'common.dart';

/// 独立的画面描述方案,正文快照随画布保存。
class PromptAssetChoices extends ConsumerWidget {
  const PromptAssetChoices({super.key});

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    List<TagEntry> entries,
  ) async {
    final canvasId = ref.read(canvasWorkspaceProvider).activeId;
    final current = ref.read(generateProvider).promptAsset;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            key: const ValueKey('prompt-asset-none'),
            leading: const Icon(Icons.block_outlined),
            title: const Text('不使用'),
            onTap: () => Navigator.pop(sheetContext, ''),
          ),
          for (final entry in entries)
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                entry.positive,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: entry.id == current?.id
                  ? Icon(Icons.check, color: context.scheme.primary)
                  : null,
              onTap: () => Navigator.pop(sheetContext, entry.id),
            ),
        ],
      ),
    );
    if (picked == null ||
        !context.mounted ||
        ref.read(canvasWorkspaceProvider).activeId != canvasId) {
      return;
    }
    final entry = entries.where((entry) => entry.id == picked).firstOrNull;
    ref.read(generateProvider.notifier).selectPromptAsset(entry);
  }

  Future<void> _saveDescription(
    BuildContext context,
    WidgetRef ref, {
    bool create = false,
  }) async {
    final current = create ? null : ref.read(generateProvider).promptAsset;
    final canvasId = ref.read(canvasWorkspaceProvider).activeId;
    final library = ref.read(tagLibraryProvider).value;
    final savedEntry = current == null
        ? null
        : library?.entries.where((entry) => entry.id == current.id).firstOrNull;
    TagEntry? saved;
    final result = await Navigator.of(context).push<bool>(
      sharedAxisResultRoute<bool>(
        PromptAssetEditorPage(
          category: TagCategory.promptAssets,
          entry: savedEntry?.copyWith(
            positive: current!.positive,
            negative: current.negative,
          ),
          initialName: current?.name,
          initialPositive: current?.positive,
          initialPositiveRaw: current?.positiveRaw ?? '',
          onSaved: (entry) => saved = entry,
        ),
      ),
    );
    if (result != true ||
        saved == null ||
        !context.mounted ||
        ref.read(canvasWorkspaceProvider).activeId != canvasId) {
      return;
    }
    ref.read(generateProvider.notifier).selectPromptAsset(saved);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      generateProvider.select((state) => state.promptAsset),
    );
    final entries =
        ref.watch(tagLibraryProvider).value?.of(TagCategory.promptAssets) ??
        const <TagEntry>[];
    final sorted = [...entries]..sort((a, b) => a.name.compareTo(b.name));
    final scheme = context.scheme;
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 13, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SkinIcon(Icons.auto_awesome_outlined),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      context.l10n.prompt,
                      style: context.texts.bodyLarge!.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  RoundIconBtn(
                    Icons.grid_view,
                    tooltip: context.l10n.promptAssetsTitle,
                    onTap: () =>
                        ref.read(shellIndexProvider.notifier).select(kTabImage),
                  ),
                  const SizedBox(width: 6),
                  RoundIconBtn(
                    Icons.add,
                    key: const ValueKey('prompt-asset-save-description'),
                    tooltip: context.l10n.addCharacterAsset,
                    onTap: () => _saveDescription(context, ref, create: true),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: current?.name ?? context.l10n.prompt,
                    child: Material(
                      color: current == null
                          ? scheme.surfaceContainerHighest
                          : scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(9),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('prompt-asset-choice'),
                        onTap: sorted.isEmpty && current == null
                            ? () => _saveDescription(context, ref)
                            : () => _choose(context, ref, sorted),
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: Icon(
                            current == null ? Icons.add : Icons.check,
                            color: current == null
                                ? scheme.primary
                                : scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () => _saveDescription(context, ref),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (current != null)
                            Text(
                              current.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.texts.labelLarge,
                            ),
                          Text(
                            current?.positive ?? context.l10n.tapToEditPrompt,
                            key: const ValueKey('prompt-asset-description'),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.bodyMedium!.copyWith(
                              height: 1.5,
                              color: current == null
                                  ? scheme.outline
                                  : scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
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
}

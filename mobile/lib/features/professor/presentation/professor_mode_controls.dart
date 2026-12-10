import 'package:flutter/material.dart';

import '../../rag/data/hybrid_rag_engine.dart';
import '../domain/professor_models.dart';

/// Shared, compact Professor Mode controls reused across both
/// [AiStudyAssistantTab] and [AiChatConversationScreen] to keep the UI calm,
/// responsive on narrow screens (`>= 320px`), and 100% RTL/LTR + Dark/Light safe.
class ProfessorModeControlBar extends StatelessWidget {
  const ProfessorModeControlBar({
    super.key,
    required this.config,
    required this.sourceCount,
    required this.profile,
    required this.memory,
    required this.onConfigChanged,
    this.compact = false,
  });

  final ProfessorSessionConfig config;
  final int sourceCount;
  final ProfessorDocumentProfile profile;
  final ProfessorLearningMemory memory;
  final ValueChanged<ProfessorSessionConfig> onConfigChanged;
  final bool compact;

  Future<void> _pickExplanationStyle(BuildContext context, bool isAr) async {
    final chosen = await showModalBottomSheet<ProfessorExplanationStyle>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                isAr ? 'اختر أسلوب الشرح الأكاديمي' : 'Choose Explanation Style',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final style in ProfessorExplanationStyle.values)
              ListTile(
                leading: Icon(
                  style == config.explanationStyle
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(style.localizedLabel(isAr)),
                selected: style == config.explanationStyle,
                onTap: () => Navigator.of(ctx).pop(style),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != config.explanationStyle) {
      onConfigChanged(config.copyWith(explanationStyle: chosen));
    }
  }

  Future<void> _showContextInspector(BuildContext context, bool isAr) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAr
                      ? 'تخصص الجلسة والذاكرة التعليمية'
                      : 'Session Expertise & Learning Memory',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  isAr
                      ? 'المصادر المعتمدة في هذه الجلسة فقط ($sourceCount):'
                      : 'Sources scoped strictly to this session ($sourceCount):',
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                if (profile.documentTitles.isEmpty)
                  Text(
                    isAr
                        ? 'لا توجد ملفات مرتبطة بهذه الجلسة بعد.'
                        : 'No files linked to this session yet.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  )
                else
                  for (final t in profile.documentTitles)
                    Text('• $t', style: Theme.of(ctx).textTheme.bodySmall),
                if (profile.detectedDomain.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${isAr ? "المجال والموضوع:" : "Domain & Focus:"} ${profile.detectedDomain}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
                if (profile.sectionOutline.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    isAr ? 'هيكل الأقسام:' : 'Section Outline:',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  for (final sec in profile.sectionOutline.take(6))
                    Text('• $sec', style: Theme.of(ctx).textTheme.bodySmall),
                ],
                if (!memory.isEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    isAr ? 'المفاهيم المشروحة في الجلسة:' : 'Explained Concepts:',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  Text(
                    memory.explainedConcepts.isEmpty
                        ? '-'
                        : memory.explainedConcepts.join(' • '),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
                if (profile.unextractedWarnings.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    isAr
                        ? 'وحدات بصرية/صوتية غير مستخرجة:'
                        : 'Unextracted visual/audio units:',
                    style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                  ),
                  for (final w in profile.unextractedWarnings)
                    Text('• $w', style: Theme.of(ctx).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: compact ? 6 : 10,
      ),
      decoration: BoxDecoration(
        color: config.enabled
            ? scheme.secondaryContainer.withValues(alpha: 0.45)
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: config.enabled
              ? scheme.primary.withValues(alpha: 0.35)
              : scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.workspace_premium_outlined,
                size: 20,
                color: config.enabled ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'وضع الأستاذ الأكاديمي' : 'Professor Mode',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    Text(
                      config.enabled
                          ? '${config.teachingLevel.localizedLabel(isAr)} • ${config.explanationStyle.localizedLabel(isAr)}'
                          : (isAr
                              ? 'شرح جامعي عميق موثق من مصادرك'
                              : 'Academic expert teaching from scoped sources'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey('professor_mode_switch'),
                value: config.enabled,
                onChanged: (v) => onConfigChanged(config.copyWith(enabled: v)),
              ),
            ],
          ),
          if (config.enabled) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final lvl in ProfessorTeachingLevel.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(lvl.localizedLabel(isAr)),
                        selected: config.teachingLevel == lvl,
                        onSelected: (_) =>
                            onConfigChanged(config.copyWith(teachingLevel: lvl)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ActionChip(
                  key: const ValueKey('professor_style_picker'),
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.auto_stories_outlined, size: 16),
                  label: Text(
                    '${isAr ? "الأسلوب:" : "Style:"} ${config.explanationStyle.localizedLabel(isAr)}',
                  ),
                  onPressed: () => _pickExplanationStyle(context, isAr),
                ),
                ActionChip(
                  key: const ValueKey('professor_context_inspector'),
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.account_tree_outlined, size: 16),
                  label: Text(
                    isAr
                        ? 'مصادر الأستاذ ($sourceCount)'
                        : 'Professor Sources ($sourceCount)',
                  ),
                  onPressed: () => _showContextInspector(context, isAr),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Interactive follow-up pedagogy buttons rendered cleanly under assistant replies
/// when Professor Mode is enabled.
class ProfessorQuickActionBar extends StatelessWidget {
  const ProfessorQuickActionBar({
    super.key,
    required this.topicHint,
    required this.disabled,
    required this.onActionTap,
  });

  final String topicHint;
  final bool disabled;
  final void Function(ProfessorQuickAction action, String prompt) onActionTap;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final action in ProfessorQuickAction.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(action.localizedLabel(isAr)),
                onPressed: disabled
                    ? null
                    : () => onActionTap(
                          action,
                          action.buildFollowUpPrompt(topicHint, isAr),
                        ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Displays verified source citations with formatted real locators (file, page,
/// section, slide, sheet, row, or audio timestamp) without inventing missing labels.
class ProfessorVerifiedCitationsBlock extends StatelessWidget {
  const ProfessorVerifiedCitationsBlock({
    super.key,
    required this.citations,
  });

  final List<RagCitation> citations;

  @override
  Widget build(BuildContext context) {
    if (citations.isEmpty) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 18),
        Text(
          isAr ? 'المصادر الموثّقة:' : 'Verified Sources:',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 6),
        for (final c in citations)
          Builder(
            builder: (context) {
              final line =
                  ProfessorSourceFormatter.formatCitationLine(c, isAr);
              final isRtlQuote =
                  RegExp(r'[\u0600-\u06FF]').hasMatch(c.sourceQuote);
              return Directionality(
                textDirection:
                    isAr || isRtlQuote ? TextDirection.rtl : TextDirection.ltr,
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    '• $line',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../data/ai_chat_repository.dart';
import 'ai_chat_conversation_screen.dart';

/// Modern, strictly source-isolated AI Chat hub:
/// - New conversations ALWAYS start with 0 attached sources (never auto-links global docs).
/// - Supports conversation history, Rename, and Delete (with confirmation; preserves shared files).
class AiChatTab extends ConsumerStatefulWidget {
  const AiChatTab({super.key});

  @override
  ConsumerState<AiChatTab> createState() => _AiChatTabState();
}

class _AiChatTabState extends ConsumerState<AiChatTab> {
  int _refreshTick = 0;
  bool _busyAction = false;

  Future<void> _openConversation(ChatConversationRecord conv) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiChatConversationScreen(conversation: conv),
      ),
    );
    if (mounted) setState(() => _refreshTick++);
  }

  /// Creates a brand-new conversation with ZERO attached documents.
  Future<void> _createChat() async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      final chatRepo = ref.read(aiChatRepositoryProvider);
      final id = await chatRepo.createConversation(
        title: isAr ? 'محادثة جديدة' : 'New Chat',
        selectedDocumentIds: const <String>[],
        sessionType: 'chat',
      );
      if (!mounted) return;
      final created = await chatRepo.getConversation(id);
      setState(() => _refreshTick++);
      if (created != null && mounted) {
        await _openConversation(created);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _renameChat(ChatConversationRecord conv) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final ctrl = TextEditingController(text: conv.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'إعادة تسمية المحادثة' : 'Rename Conversation'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: isAr ? 'العنوان الجديد' : 'New Title',
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(isAr ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newTitle != null && newTitle.isNotEmpty) {
      await ref.read(aiChatRepositoryProvider).renameConversation(conv.id, newTitle);
      if (mounted) setState(() => _refreshTick++);
    }
  }

  Future<void> _deleteChat(ChatConversationRecord conv) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'حذف المحادثة؟' : 'Delete Conversation?'),
        content: Text(
          isAr
              ? 'سيتم حذف رسائل هذه المحادثة وفصل مصادرها فقط؛ لن تُحذف الملفات الأصلية المستخدمة في محادثات أخرى.'
              : 'This deletes only this chat history and detaches its sources. Shared source files remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(aiChatRepositoryProvider).deleteConversation(conv.id);
      if (mounted) setState(() => _refreshTick++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final scheme = Theme.of(context).colorScheme;
    final chatRepo = ref.watch(aiChatRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'المحادثة الذكية' : 'AI Chat'),
        actions: [
          FilledButton.tonalIcon(
            onPressed: _busyAction ? null : _createChat,
            icon: const Icon(Icons.add_comment_outlined, size: 18),
            label: Text(isAr ? 'جديدة' : 'New'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<List<ChatConversationRecord>>(
        key: ValueKey(_refreshTick),
        future: chatRepo.listConversations(sessionType: 'chat'),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, color: scheme.error, size: 36),
                    const SizedBox(height: 8),
                    Text('${snapshot.error}', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(() => _refreshTick++),
                      child: Text(isAr ? 'إعادة المحاولة' : 'Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          final convs = snapshot.data ?? const <ChatConversationRecord>[];
          if (convs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.auto_awesome_outlined,
                        size: 40,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isAr ? 'ابدأ محادثة ذكية معزولة المصادر' : 'Start an Isolated AI Chat',
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isAr
                          ? 'تبدأ كل محادثة جديدة بسياق نظيف؛ يمكنك الدردشة مباشرةً أو إرفاق ملفات خاصة بهذه المحادثة فقط.'
                          : 'Every new chat starts clean with zero cross-talk. Chat directly or attach files scoped only to this conversation.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: _createChat,
                      icon: const Icon(Icons.add_comment_outlined),
                      label: Text(
                        isAr ? 'بدء محادثة جديدة' : 'Start New Chat',
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: convs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final conv = convs[index];
              final docCount = conv.selectedDocumentIds.length;
              return Card(
                elevation: 0,
                color: scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
                  leading: CircleAvatar(
                    backgroundColor: scheme.primaryContainer,
                    child: Icon(
                      docCount > 0
                          ? Icons.description_outlined
                          : Icons.chat_bubble_outline,
                      color: scheme.onPrimaryContainer,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    conv.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    docCount > 0
                        ? '$docCount ${isAr ? "مصادر مرتبطة" : "linked sources"} • ${conv.modelId}'
                        : '${isAr ? "محادثة عامة" : "General chat"} • ${conv.modelId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _openConversation(conv),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'rename') _renameChat(conv);
                      if (action == 'delete') _deleteChat(conv);
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem<String>(
                        value: 'rename',
                        child: Row(
                          children: [
                            const Icon(Icons.edit_outlined, size: 18),
                            const SizedBox(width: 8),
                            Text(isAr ? 'إعادة تسمية' : 'Rename'),
                          ],
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline, size: 18, color: scheme.error),
                            const SizedBox(width: 8),
                            Text(
                              isAr ? 'حذف' : 'Delete',
                              style: TextStyle(color: scheme.error),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

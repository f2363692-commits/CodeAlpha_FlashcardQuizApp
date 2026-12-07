import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/localization/l10n/app_localizations.dart';
import '../core/theme/app_theme.dart';
import '../features/ai_chat/presentation/ai_chat_tab.dart';
import '../features/ai_generator/presentation/ai_generator_tab.dart';
import '../features/decks/presentation/decks_tab.dart';
import '../features/flashcards/presentation/study_home_tab.dart';
import '../features/interactive_quiz/presentation/interactive_quiz_tab.dart';
import '../features/settings/presentation/settings_tab.dart';
import '../features/statistics/presentation/statistics_tab.dart';
import '../features/study_assistant/presentation/ai_study_assistant_tab.dart';
import 'providers.dart';

class FlashcardQuizApp extends ConsumerWidget {
  const FlashcardQuizApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      locale: settings.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      themeMode: settings.themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const AppShell(),
    );
  }
}

/// Final Phase 7 AppShell implementing the 5 approved primary sections:
/// 1. Flashcards (with direct 1-tap hub access to Study, Decks, Statistics, Settings)
/// 2. AI Flashcard Generator
/// 3. AI Study Assistant
/// 4. Interactive Quiz
/// 5. AI Chat
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  static const _pages = <Widget>[
    FlashcardsHubTab(),
    AiGeneratorTab(),
    AiStudyAssistantTab(),
    InteractiveQuizTab(),
    AiChatTab(),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return Scaffold(
      body: _pages[_selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() => _selectedIndex = index),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.style_outlined),
            selectedIcon: const Icon(Icons.style),
            label: isAr ? 'البطاقات' : l10n.navStudy,
          ),
          NavigationDestination(
            icon: const Icon(Icons.auto_awesome_outlined),
            selectedIcon: const Icon(Icons.auto_awesome),
            label: isAr ? 'المولّد' : 'Generator',
          ),
          NavigationDestination(
            icon: const Icon(Icons.school_outlined),
            selectedIcon: const Icon(Icons.school),
            label: isAr ? 'المساعد' : 'Assistant',
          ),
          NavigationDestination(
            icon: const Icon(Icons.quiz_outlined),
            selectedIcon: const Icon(Icons.quiz),
            label: isAr ? 'اختبار' : 'Quiz',
          ),
          NavigationDestination(
            icon: const Icon(Icons.chat_bubble_outline),
            selectedIcon: const Icon(Icons.chat_bubble),
            label: isAr ? 'المحادثة' : 'AI Chat',
          ),
        ],
      ),
    );
  }
}

/// Primary Flashcards Hub preserving 1-tap access to Study, Decks, Statistics,
/// and Settings without deleting or hiding any legacy functionality.
class FlashcardsHubTab extends StatefulWidget {
  const FlashcardsHubTab({super.key});

  @override
  State<FlashcardsHubTab> createState() => _FlashcardsHubTabState();
}

class _FlashcardsHubTabState extends State<FlashcardsHubTab> {
  int _subIndex = 0;

  static const _subPages = <Widget>[
    StudyHomeTab(),
    DecksTab(),
    StatisticsTab(),
    SettingsTab(),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: theme.colorScheme.surfaceContainerLow,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _HubChip(
                    icon: Icons.style_outlined,
                    label: l10n.navStudy,
                    selected: _subIndex == 0,
                    onTap: () => setState(() => _subIndex = 0),
                  ),
                  const SizedBox(width: 8),
                  _HubChip(
                    icon: Icons.folder_outlined,
                    label: l10n.navDecks,
                    selected: _subIndex == 1,
                    onTap: () => setState(() => _subIndex = 1),
                  ),
                  const SizedBox(width: 8),
                  _HubChip(
                    icon: Icons.bar_chart_outlined,
                    label: l10n.navStats,
                    selected: _subIndex == 2,
                    onTap: () => setState(() => _subIndex = 2),
                  ),
                  const SizedBox(width: 8),
                  _HubChip(
                    icon: Icons.settings_outlined,
                    label: l10n.navSettings,
                    selected: _subIndex == 3,
                    onTap: () => setState(() => _subIndex = 3),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _subPages[_subIndex],
        ),
      ],
    );
  }
}

class _HubChip extends StatelessWidget {
  const _HubChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      avatar: Icon(icon, size: 15),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

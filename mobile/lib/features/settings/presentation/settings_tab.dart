import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/providers.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/localization/l10n/app_localizations.dart';
import '../../../core/motion/motion.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../backup/data/backup_service.dart';
import '../../backup/data/google_drive_backup_service.dart';

class SettingsTab extends ConsumerStatefulWidget {
  const SettingsTab({super.key});

  @override
  ConsumerState<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<SettingsTab> {
  bool _busyBackup = false;

  Future<void> _exportBackup({required bool asZip}) async {
    if (_busyBackup) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busyBackup = true);
    try {
      final service = ref.read(backupServiceProvider);
      final file =
          asZip ? await service.exportZipFile() : await service.exportJsonFile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.backupSuccess} (${file.path})')),
      );
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)]),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorGeneric)),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<DuplicateImportStrategy?> _askConflictStrategy() {
    final l10n = AppLocalizations.of(context);
    return showDialog<DuplicateImportStrategy>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.importConflictTitle),
        children: [
          SimpleDialogOption(
            onPressed: () =>
                Navigator.of(ctx).pop(DuplicateImportStrategy.skip),
            child: Text(l10n.importSkip),
          ),
          SimpleDialogOption(
            onPressed: () =>
                Navigator.of(ctx).pop(DuplicateImportStrategy.overwrite),
            child: Text(l10n.importOverwrite),
          ),
          SimpleDialogOption(
            onPressed: () =>
                Navigator.of(ctx).pop(DuplicateImportStrategy.importAsCopy),
            child: Text(l10n.importCopy),
          ),
        ],
      ),
    );
  }

  Future<void> _importBackup() async {
    if (_busyBackup) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busyBackup = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json', 'zip'],
      );
      final path = picked?.files.firstOrNull?.path;
      if (path == null || !mounted) return;

      final strategy = await _askConflictStrategy();
      if (strategy == null || !mounted) return;

      final result = await ref.read(backupServiceProvider).importFromFile(
            filePath: path,
            strategy: strategy,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.importSuccess(result.cardsImported, result.decksImported),
            ),
          ),
        );
      }
    } on BackupFormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.importError(e.message))),
        );
      }
    } on MediaValidationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.importError(e.message))),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorGeneric)),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _uploadToGoogleDrive() async {
    if (_busyBackup) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busyBackup = true);
    try {
      final entry =
          await ref.read(googleDriveBackupServiceProvider).uploadBackup();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.googleBackupSuccess(entry.name))),
        );
      }
    } on GoogleBackupException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorGeneric)),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _restoreFromGoogleDrive() async {
    if (_busyBackup) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busyBackup = true);
    List<DriveBackupEntry> backups;
    try {
      backups = await ref.read(googleDriveBackupServiceProvider).listBackups();
    } on GoogleBackupException catch (e) {
      if (mounted) {
        setState(() => _busyBackup = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() => _busyBackup = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorGeneric)),
        );
      }
      return;
    }

    if (!mounted) return;
    setState(() => _busyBackup = false);

    if (backups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.googleNoBackups)),
      );
      return;
    }

    final dateFmt = DateFormat.yMMMd().add_Hm();
    final selected = await showModalBottomSheet<DriveBackupEntry>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              l10n.googleRestoreFromDrive,
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            for (final item in backups)
              ListTile(
                leading: const Icon(Icons.cloud_download_outlined),
                title: Text(item.name),
                subtitle: Text(
                  item.modifiedTime != null
                      ? dateFmt.format(item.modifiedTime!.toLocal())
                      : '${item.sizeBytes} B',
                ),
                onTap: () => Navigator.of(ctx).pop(item),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;

    final strategy = await _askConflictStrategy();
    if (strategy == null || !mounted) return;

    setState(() => _busyBackup = true);
    try {
      final result =
          await ref.read(googleDriveBackupServiceProvider).restoreBackup(
                fileId: selected.id,
                strategy: strategy,
              );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.importSuccess(result.cardsImported, result.decksImported),
            ),
          ),
        );
      }
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.importError(e.message))),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _confirmClearAll() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.clearAllData),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.clearAllDataConfirm),
            const SizedBox(height: 16),
            SlideToConfirm(
              label: l10n.slideToConfirmLabel,
              confirmedLabel: l10n.confirmedLabel,
              onConfirmed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await ref.read(syncDiagnosticsRepositoryProvider).clearAllLocalData();
    try {
      await ref.read(googleAccountControllerProvider.notifier).signOut();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final googleAccountAsync = ref.watch(googleAccountControllerProvider);
    final statsAsync = ref.watch(statisticsSummaryProvider);
    final isDarkEffective = settings.themeMode == ThemeMode.dark ||
        (settings.themeMode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navSettings)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.settingsLanguage,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: settings.localeCode,
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(
                          l10n.languageSystem,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'ar',
                        child: Text(
                          l10n.languageArabic,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'en',
                        child: Text(
                          l10n.languageEnglish,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (val) => controller.setLocaleCode(val),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.settingsTheme,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  InteractiveThemeSwitch(
                    value: isDarkEffective,
                    title: l10n.darkModeLabel,
                    subtitle: l10n.darkModeSubtitle,
                    onChanged: (dark) => controller.setThemeMode(
                      dark ? ThemeMode.dark : ThemeMode.light,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text(l10n.themeSystem),
                        icon: const Icon(Icons.brightness_auto),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text(l10n.themeLight),
                        icon: const Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text(l10n.themeDark),
                        icon: const Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (set) =>
                        controller.setThemeMode(set.first),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.settingsFsrsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l10n.settingsDesiredRetention),
                      Text('${(settings.desiredRetention * 100).round()}%'),
                    ],
                  ),
                  ElasticSlider(
                    value: settings.desiredRetention,
                    min: 0.75,
                    max: 0.97,
                    divisions: 22,
                    semanticLabel: l10n.settingsDesiredRetention,
                    valueFormatter: (v) => '${(v * 100).round()}%',
                    onChanged: (val) {
                      controller.setFsrsSettings(
                        desiredRetention: val,
                        maximumIntervalDays: settings.maximumIntervalDays,
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: settings.maximumIntervalDays,
                    decoration: InputDecoration(
                      labelText: l10n.settingsMaxInterval,
                    ),
                    items: const [
                      DropdownMenuItem(value: 180, child: Text('180')),
                      DropdownMenuItem(value: 365, child: Text('365')),
                      DropdownMenuItem(value: 1825, child: Text('1825 (5y)')),
                      DropdownMenuItem(
                        value: 36500,
                        child: Text('36500 (100y)'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        controller.setFsrsSettings(
                          desiredRetention: settings.desiredRetention,
                          maximumIntervalDays: val,
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.add_to_drive_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.googleDriveTitle,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  googleAccountAsync.when(
                    data: (account) {
                      if (account == null) {
                        return FilledButton.icon(
                          onPressed: _busyBackup
                              ? null
                              : () => ref
                                  .read(googleAccountControllerProvider.notifier)
                                  .signIn(),
                          icon: const Icon(Icons.login),
                          label: Text(l10n.googleSignIn),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const CircleAvatar(
                              child: Icon(Icons.account_circle),
                            ),
                            title: Text(account.displayName ?? account.email),
                            subtitle: Text(account.email),
                            trailing: TextButton(
                              onPressed: () => ref
                                  .read(googleAccountControllerProvider.notifier)
                                  .signOut(),
                              child: Text(l10n.googleSignOut),
                            ),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed:
                                _busyBackup ? null : _uploadToGoogleDrive,
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: Text(l10n.googleBackupNow),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed:
                                _busyBackup ? null : _restoreFromGoogleDrive,
                            icon: const Icon(Icons.cloud_download_outlined),
                            label: Text(l10n.googleRestoreFromDrive),
                          ),
                        ],
                      );
                    },
                    loading: () => const ShimmerEffect(
                      child: SkeletonBox(
                        height: 44,
                        borderRadius: 12,
                      ),
                    ),
                    error: (err, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          err is GoogleBackupException
                              ? err.message
                              : l10n.errorGeneric,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () => ref
                              .read(googleAccountControllerProvider.notifier)
                              .signIn(),
                          icon: const Icon(Icons.login),
                          label: Text(l10n.googleSignIn),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.googleSaveViaShareHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.settingsBackupTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  if (_busyBackup) const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed:
                        _busyBackup ? null : () => _exportBackup(asZip: false),
                    icon: const Icon(Icons.download_outlined),
                    label: Text(l10n.exportJson),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed:
                        _busyBackup ? null : () => _exportBackup(asZip: true),
                    icon: const Icon(Icons.archive_outlined),
                    label: Text(l10n.exportZip),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: _busyBackup ? null : _importBackup,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(l10n.importBackup),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.storage_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.localStorageTitle,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.localRecordsSummary(
                      statsAsync.valueOrNull?.totalCards ?? 0,
                      statsAsync.valueOrNull?.totalDecks ?? 0,
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.localOfflineOnlyNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _confirmClearAll,
            icon: Icon(
              Icons.delete_forever_outlined,
              color: Theme.of(context).colorScheme.error,
            ),
            label: Text(
              l10n.clearAllData,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}

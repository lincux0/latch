import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/gateway/gateway_providers.dart';
import '../../../core/platform/app_platform_policy.dart';
import '../../../core/gateway/host_console_gateway.dart';
import '../../../core/security/biometric_authenticator.dart';
import '../../../core/security/security_providers.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/blurred_edge_fade.dart';
import '../../../widgets/console_input_bar.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/pill_badge.dart';
import '../../../widgets/surface_card.dart';
import '../../hosts/models/host_profile.dart';
import '../models/command_history.dart';
import '../models/terminal_output.dart';

enum _ActionType { serviceLogs, diskUsage, listeningPorts, restartService }

class _ActionDeckItem {
  const _ActionDeckItem({
    required this.type,
    required this.title,
    required this.subtitle,
  });

  final _ActionType type;
  final String title;
  final String subtitle;
}

const List<_ActionDeckItem> _actions = <_ActionDeckItem>[
  _ActionDeckItem(
    type: _ActionType.serviceLogs,
    title: '服务日志',
    subtitle: 'journalctl 最近日志',
  ),
  _ActionDeckItem(
    type: _ActionType.diskUsage,
    title: '磁盘 Top',
    subtitle: '目录占用排行',
  ),
  _ActionDeckItem(
    type: _ActionType.listeningPorts,
    title: '监听端口',
    subtitle: 'ss -tulpn',
  ),
  _ActionDeckItem(
    type: _ActionType.restartService,
    title: '重启服务',
    subtitle: 'systemctl restart',
  ),
];

class CommandDeckPage extends ConsumerStatefulWidget {
  const CommandDeckPage({
    super.key,
    required this.host,
    required this.onHandoffToAgent,
  });

  final HostProfile host;
  final ValueChanged<String> onHandoffToAgent;

  @override
  ConsumerState<CommandDeckPage> createState() => _CommandDeckPageState();
}

class _CommandDeckPageState extends ConsumerState<CommandDeckPage> {
  final TextEditingController _commandController = TextEditingController();
  late final CommandHistory<_CommandEntry> _history =
      CommandHistory<_CommandEntry>(sizeOf: _commandEntryBytes);
  int _nextId = 1;
  int _draftRevision = 0;
  bool _running = false;
  _CommandEntry? _runningEntry;
  StreamSubscription<CommandStreamEventView>? _activeStreamSubscription;
  Completer<void>? _activeStreamDone;
  ByteConversionSink? _activeUtf8Sink;
  Timer? _streamRefreshTimer;

  @override
  void initState() {
    super.initState();
    _commandController.addListener(_onDraftChanged);
  }

  void _onDraftChanged() {
    _draftRevision++;
  }

  @override
  void dispose() {
    _streamRefreshTimer?.cancel();
    _activeUtf8Sink = null;
    _runningEntry = null;
    final done = _activeStreamDone;
    if (done != null && !done.isCompleted) {
      done.complete();
    }
    unawaited(_activeStreamSubscription?.cancel());
    _commandController.removeListener(_onDraftChanged);
    _commandController.dispose();
    super.dispose();
  }

  void _onActiveOutput(String text) {
    final entry = _runningEntry;
    if (entry == null || text.isEmpty) {
      return;
    }
    entry.feedOutput(text);
    if (!mounted || _streamRefreshTimer != null) {
      return;
    }
    _streamRefreshTimer = Timer(const Duration(milliseconds: 50), () {
      _streamRefreshTimer = null;
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final sendOnEnter = ref.watch(
      appSettingsProvider.select((settings) => settings.sendCommandOnEnter),
    );
    final showQuickActions = ref.watch(
      appSettingsProvider.select((settings) => settings.showQuickActions),
    );
    final liquidGlass = ref.watch(
      appSettingsProvider.select((settings) => settings.liquidGlass),
    );
    final policy = ref.watch(appPlatformPolicyProvider);
    final entries = _history.entries;
    final evicted = _history.evictedCount;
    final liveEntry = _runningEntry;
    final hasAnyEntry = liveEntry != null || entries.isNotEmpty;
    final inputBar = ConsoleInputBar(
      key: const ValueKey<String>('command-input-bar'),
      glassEnabled: liquidGlass,
      fieldKey: const ValueKey<String>('command-input-field'),
      sendButtonKey: const ValueKey<String>('run-command-button'),
      controller: _commandController,
      hintText: sendOnEnter ? '输入命令，回车执行…' : '输入命令…',
      enabled: true,
      busy: _running,
      sendEnabled: !_running,
      minLines: 1,
      maxLines: sendOnEnter ? 1 : 3,
      keyboardType: sendOnEnter
          ? TextInputType.text
          : TextInputType.multiline,
      textInputAction: sendOnEnter
          ? TextInputAction.send
          : TextInputAction.newline,
      autocorrect: true,
      enableSuggestions: true,
      style: AppTextStyles.mono(
        size: 13.5,
        color: colors.textPrimary,
        height: 1.3,
      ),
      onSend: () => _submitCommand(_commandController.text, fromInput: true),
      onSubmitted: sendOnEnter
          ? (_) => _submitCommand(_commandController.text, fromInput: true)
          : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = useWideLayout(context, policy);
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        final inputBottomPadding = bottomInset + (desktop ? 116.0 : 108.0);
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: Column(
                children: <Widget>[
                  if (showQuickActions) ...<Widget>[
                    if (desktop)
                      ..._buildDesktopQuickActions(context)
                    else ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.sm,
                          AppSpacing.md,
                          AppSpacing.xs,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text('快捷动作', style: text.titleMedium),
                        ),
                      ),
                      SizedBox(
                        height: 36 + MediaQuery.textScalerOf(context).scale(40),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                          ),
                          itemCount: _actions.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: AppSpacing.sm),
                          itemBuilder: (context, index) => SizedBox(
                            width: 176,
                            child: _buildActionCard(_actions[index]),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                  Expanded(
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: !hasAnyEntry
                    ? Padding(
                        padding: EdgeInsets.only(
                          bottom: bottomInset + (desktop ? 84 : 76),
                        ),
                        child: const EmptyState(
                          icon: Icons.terminal_rounded,
                          title: '还没有命令块',
                        ),
                      )
                    : Column(
                        children: <Widget>[
                          if (evicted > 0)
                            Container(
                              key: const ValueKey<String>(
                                'command-history-trimmed-notice',
                              ),
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(
                                AppSpacing.md,
                                AppSpacing.xs,
                                AppSpacing.md,
                                0,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceRaised,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '已清理 $evicted 条较早命令输出（最多保留 '
                                '${_history.maxEntries} 条 / '
                                '${(_history.maxBytes ~/ (1024 * 1024))}MB）',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          Expanded(
                            child: ListView.separated(
                              padding: EdgeInsets.fromLTRB(
                                AppSpacing.md,
                                AppSpacing.xs,
                                AppSpacing.md,
                                inputBottomPadding,
                              ),
                              itemCount:
                                  entries.length + (liveEntry != null ? 1 : 0),
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: AppSpacing.sm),
                              itemBuilder: (context, index) {
                                final _CommandEntry entry;
                                final bool isLatest;
                                if (liveEntry != null && index == 0) {
                                  entry = liveEntry;
                                  isLatest = true;
                                } else {
                                  final historyIndex = liveEntry != null
                                      ? index - 1
                                      : index;
                                  entry = entries[historyIndex];
                                  isLatest =
                                      liveEntry == null && historyIndex == 0;
                                }
                                return _CommandBlockCard(
                                  key: ValueKey<String>(
                                    'command-block-${entry.id}',
                                  ),
                                  entry: entry,
                                  isLatest: isLatest,
                                  collapseTrigger: _nextId,
                                  onHandoff: () => widget.onHandoffToAgent(
                                    _buildHandoffContext(entry),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: BlurredEdgeFade(
                        color: colors.background,
                        height: 92,
                        blur: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
            Positioned(
              left: 0,
              right: 0,
              bottom: bottomInset,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  desktop ? 24 : AppSpacing.md,
                  0,
                  desktop ? 24 : AppSpacing.md,
                  desktop ? 20 : AppSpacing.xs,
                ),
                child: desktop
                    ? Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1080),
                          child: inputBar,
                        ),
                      )
                    : inputBar,
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildDesktopQuickActions(BuildContext context) {
    final text = context.latchText;
    final scaler = MediaQuery.textScalerOf(context);
    final height =
        70 + (scaler.scale(13) - 13).clamp(0.0, 30.0) * 2;
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text('快捷动作', style: text.titleMedium),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: <Widget>[
            for (var index = 0; index < _actions.length; index++) ...<Widget>[
              if (index > 0) const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SizedBox(
                  height: height,
                  child: _buildActionCard(_actions[index]),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
    ];
  }

  Widget _buildActionCard(_ActionDeckItem action) {
    final colors = context.latchColors;
    final text = context.latchText;
    return SurfaceCard(
      key: ValueKey<String>('action-card-${action.type.name}'),
      padding: const EdgeInsets.all(AppSpacing.sm),
      onTap: () => _openAction(action),
      child: Row(
        children: [
          Icon(
            switch (action.type) {
              _ActionType.serviceLogs => Icons.subject_rounded,
              _ActionType.diskUsage => Icons.storage_rounded,
              _ActionType.listeningPorts => Icons.lan_outlined,
              _ActionType.restartService => Icons.restart_alt_rounded,
            },
            size: 21,
            color: action.type == _ActionType.restartService
                ? colors.warning
                : colors.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  action.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  action.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAction(_ActionDeckItem action) async {
    final command = await AppBottomSheet.show<String>(
      context: context,
      title: action.title,
      subtitle: action.subtitle,
      child: _ActionFormSheet(action: action),
    );
    if (command == null || command.isEmpty || !mounted) {
      return;
    }
    await _submitCommand(command);
  }

  Future<void> _submitCommand(
    String rawCommand, {
    bool fromInput = false,
  }) async {
    final command = rawCommand.trim();
    if (command.isEmpty || _running) {
      return;
    }
    final submittedRevision = _draftRevision;
    final submittedText = _commandController.text;
    final gateway = ref.read(hostConsoleGatewayProvider);
    final risk = gateway.evaluateCommandRisk(command);
    switch (risk.level) {
      case CommandRiskLevel.safe:
        break;
      case CommandRiskLevel.mutating:
        if (!ref.read(appSettingsProvider).skipMutatingConfirmation) {
          final confirmed = await _showMutatingConfirm(command, risk);
          if (confirmed != true || !mounted) {
            return;
          }
        }
        break;
      case CommandRiskLevel.highRisk:
        final confirmed = await _showHighRiskConfirm(command, risk);
        if (confirmed != true || !mounted) {
          return;
        }
        break;
    }

    final entry = _CommandEntry(
      id: _nextId++,
      risk: risk,
      command: command,
    );
    setState(() {
      _running = true;
      _runningEntry = entry;
    });
    final done = Completer<void>();
    _activeStreamDone = done;
    final decoderSink = const Utf8Decoder(allowMalformed: true)
        .startChunkedConversion(_ChunkedStringSink(_onActiveOutput));
    _activeUtf8Sink = decoderSink;
    CommandBlockView? finishedBlock;
    String? failure;
    StreamSubscription<CommandStreamEventView>? subscription;
    try {
      subscription = gateway
          .executeCommandStream(
            widget.host.id,
            command,
            confirmed: risk.level == CommandRiskLevel.highRisk,
          )
          .listen(
            (event) {
              switch (event.kind) {
                case CommandStreamEventKind.stdout:
                case CommandStreamEventKind.stderr:
                  decoderSink.add(event.bytes);
                case CommandStreamEventKind.finished:
                  finishedBlock = event.block;
                case CommandStreamEventKind.failed:
                  failure = event.error ?? '执行失败';
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              failure = error.toString();
            },
            onDone: () {
              if (!done.isCompleted) {
                done.complete();
              }
            },
            cancelOnError: false,
          );
      _activeStreamSubscription = subscription;
      await done.future;
    } catch (error) {
      failure = error.toString();
    } finally {
      if (identical(_activeStreamSubscription, subscription)) {
        _activeStreamSubscription = null;
      }
      if (identical(_activeStreamDone, done)) {
        _activeStreamDone = null;
      }
      if (!done.isCompleted) {
        done.complete();
      }
    }
    if (!mounted) {
      return;
    }
    if (identical(_activeUtf8Sink, decoderSink)) {
      _activeUtf8Sink = null;
      decoderSink.close();
    }
    _streamRefreshTimer?.cancel();
    _streamRefreshTimer = null;
    if (failure != null || finishedBlock == null) {
      setState(() {
        if (identical(_runningEntry, entry)) {
          _runningEntry = null;
        }
        _running = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('执行失败：${failure ?? '连接已中断'}')));
      return;
    }
    final block = finishedBlock!;
    entry.block = block;
    entry.running = false;
    if (entry.output.isEmpty && block.combinedOutput.isNotEmpty) {
      entry.feedOutput(block.combinedOutput);
    }
    setState(() {
      if (identical(_runningEntry, entry)) {
        _runningEntry = null;
      }
      _history.add(entry);
      _running = false;
      if (fromInput &&
          _draftRevision == submittedRevision &&
          _commandController.text == submittedText) {
        _commandController.clear();
      }
    });
  }

  Future<bool?> _showMutatingConfirm(String command, CommandRiskView risk) {
    final colors = context.latchColors;
    return AppBottomSheet.show<bool>(
      context: context,
      title: '确认执行变更命令',
      subtitle: risk.reason,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: colors.codeBackground,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Text(
              command,
              style: AppTextStyles.mono(
                size: 12.5,
                color: colors.textPrimary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            key: const ValueKey<String>('mutating-confirm-button'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认执行'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showHighRiskConfirm(String command, CommandRiskView risk) {
    final danger = context.latchColors.danger;
    return AppBottomSheet.show<bool>(
      context: context,
      title: '高危命令拦截',
      subtitle: '此操作可能造成服务中断或数据不可恢复',
      frosted: true,
      borderColor: danger.withValues(alpha: 0.42),
      child: _HighRiskConfirmSheet(command: command, risk: risk),
    );
  }

  static String _buildHandoffContext(_CommandEntry entry) {
    final block = entry.block!;
    final stdout = block.stdout.length > 1200
        ? block.stdout.substring(block.stdout.length - 1200)
        : block.stdout;
    final buffer = StringBuffer()
      ..writeln('请排查以下命令的失败原因：')
      ..writeln()
      ..writeln('命令: ${block.command}')
      ..writeln('退出码: ${block.exitCode}')
      ..writeln('耗时: ${block.durationMs} ms')
      ..writeln()
      ..writeln('stderr:')
      ..writeln(block.stderr.trim().isEmpty ? '(empty)' : block.stderr.trim());
    if (stdout.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('stdout:')
        ..writeln(stdout.trim());
    }
    return buffer.toString().trim();
  }
}

int _commandEntryBytes(_CommandEntry entry) {
  final block = entry.block;
  return utf8.encode(block?.command ?? entry.command).length +
      utf8.encode(block?.stdout ?? '').length +
      utf8.encode(block?.stderr ?? '').length;
}

class _ChunkedStringSink extends StringConversionSink {
  _ChunkedStringSink(this._onChunk);

  final void Function(String chunk) _onChunk;

  @override
  void add(String str) {
    if (str.isNotEmpty) {
      _onChunk(str);
    }
  }

  @override
  void addSlice(String str, int start, int end, bool isLast) {
    if (start < end) {
      _onChunk(str.substring(start, end));
    }
    if (isLast) {
      close();
    }
  }

  @override
  void close() {}
}

class _CommandEntry {
  _CommandEntry({
    required this.id,
    required this.risk,
    required this.command,
  });

  final int id;
  final CommandRiskView risk;
  final String command;
  CommandBlockView? block;
  bool running = true;
  int outputVersion = 0;
  final TerminalOutputBuffer _terminal = TerminalOutputBuffer();

  void feedOutput(String chunk) {
    _terminal.feed(chunk);
    outputVersion++;
  }

  String get output => _terminal.text;
}

class _CommandBlockCard extends StatefulWidget {
  const _CommandBlockCard({
    super.key,
    required this.entry,
    required this.isLatest,
    required this.collapseTrigger,
    required this.onHandoff,
  });

  final _CommandEntry entry;
  final bool isLatest;
  final int collapseTrigger;
  final VoidCallback onHandoff;

  @override
  State<_CommandBlockCard> createState() => _CommandBlockCardState();
}

class _CommandBlockCardState extends State<_CommandBlockCard> {
  static const int _outputVisibleLines = 12;
  static const double _outputFontSize = 11.5;
  static const double _outputLineHeight = 1.45;
  static const double _outputMaxHeight =
      AppSpacing.xs * 2 +
      _outputFontSize * _outputLineHeight * _outputVisibleLines;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _outputScrollController = ScrollController();
  late bool _expanded;
  bool _searchVisible = false;
  int _lastOutputVersion = -1;

  @override
  void initState() {
    super.initState();
    _expanded = widget.isLatest;
  }

  @override
  void didUpdateWidget(covariant _CommandBlockCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLatest != widget.isLatest ||
        (oldWidget.collapseTrigger != widget.collapseTrigger &&
            !widget.isLatest)) {
      _expanded = widget.isLatest;
      _searchVisible = false;
      if (_searchController.text.isNotEmpty) {
        _searchController.clear();
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _outputScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final entry = widget.entry;
    final block = entry.block;
    final running = entry.running || block == null;
    final statusColor = running
        ? colors.accent
        : (block.failed ? colors.danger : colors.success);
    final hasOutput = entry.output.trim().isNotEmpty;
    final output = _filteredOutput(entry);
    final outputLines = output.isEmpty ? 0 : output.split('\n').length;
    if (running && entry.outputVersion != _lastOutputVersion) {
      _lastOutputVersion = entry.outputVersion;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_outputScrollController.hasClients) {
          return;
        }
        final position = _outputScrollController.position;
        if (position.hasContentDimensions) {
          _outputScrollController.jumpTo(position.maxScrollExtent);
        }
      });
    }

    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(width: 3, color: statusColor.withValues(alpha: 0.8)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  10,
                  AppSpacing.xs,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            entry.command,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.mono(
                              size: 12.5,
                              weight: FontWeight.w600,
                              color: colors.textPrimary,
                              height: 1.4,
                            ),
                          ),
                        ),
                        if (hasOutput)
                          IconButton(
                            key: ValueKey<String>(
                              'command-search-toggle-${entry.id}',
                            ),
                            tooltip: _searchVisible ? '隐藏搜索' : '搜索输出',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: () {
                              setState(() {
                                _searchVisible = !_searchVisible;
                                if (_searchVisible) {
                                  _expanded = true;
                                } else {
                                  _searchController.clear();
                                }
                              });
                            },
                            icon: Icon(
                              _searchVisible
                                  ? Icons.search_off_rounded
                                  : Icons.search_rounded,
                              size: 18,
                            ),
                          ),
                        IconButton(
                          key: ValueKey<String>('copy-command-${entry.id}'),
                          tooltip: '复制命令',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                            width: 32,
                            height: 32,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: entry.command),
                            );
                            if (!context.mounted) {
                              return;
                            }
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(content: Text('命令已复制')),
                              );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 17),
                        ),
                        if (hasOutput)
                          IconButton(
                            key: ValueKey<String>('toggle-output-${entry.id}'),
                            tooltip: _expanded ? '收起输出' : '展开输出',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: () => setState(() {
                              _expanded = !_expanded;
                              if (!_expanded) {
                                _searchVisible = false;
                              }
                            }),
                            icon: Icon(
                              _expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      children: <Widget>[
                        PillBadge(
                          label: _riskLabel(entry.risk.level),
                          color: _riskColor(entry.risk.level, colors),
                        ),
                        if (running)
                          PillBadge(
                            label: '运行中',
                            color: colors.accent,
                            monospace: true,
                          )
                        else ...<Widget>[
                          PillBadge(
                            label: _formatDuration(block.durationMs),
                            color: colors.textSecondary,
                            monospace: true,
                          ),
                          PillBadge(
                            label: 'exit ${block.exitCode}',
                            color: statusColor,
                            monospace: true,
                          ),
                        ],
                      ],
                    ),
                    if (_expanded && (hasOutput || running)) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      if (_searchVisible) ...<Widget>[
                        TextField(
                          key: ValueKey<String>('command-search-${entry.id}'),
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          style: AppTextStyles.mono(
                            size: 12,
                            color: colors.textPrimary,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: 9,
                            ),
                            hintText: '搜索输出…',
                            prefixIcon: Icon(Icons.search_rounded, size: 17),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Container(
                        key: ValueKey<String>('command-output-${entry.id}'),
                        width: double.infinity,
                        constraints: const BoxConstraints(
                          maxHeight: _outputMaxHeight,
                        ),
                        decoration: BoxDecoration(
                          color: colors.codeBackground,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Scrollbar(
                          controller: _outputScrollController,
                          thumbVisibility: outputLines > _outputVisibleLines,
                          child: SingleChildScrollView(
                            controller: _outputScrollController,
                            padding: const EdgeInsets.all(AppSpacing.xs),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Text(
                                output.isEmpty
                                    ? (running ? '等待输出…' : '(无匹配结果)')
                                    : output,
                                softWrap: false,
                                style: AppTextStyles.mono(
                                  size: _outputFontSize,
                                  color: colors.textSecondary,
                                  height: _outputLineHeight,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (block != null && block.truncated) ...<Widget>[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          '输出已截断（单次上限 512KB）',
                          style: text.bodySmall?.copyWith(
                            color: colors.warning,
                          ),
                        ),
                      ],
                    ],
                    if (block != null && block.failed) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: ValueKey<String>('handoff-agent-${entry.id}'),
                          onPressed: widget.onHandoff,
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.danger,
                            foregroundColor: colors.background,
                          ),
                          icon: const Icon(Icons.smart_toy_outlined, size: 18),
                          label: const Text('转交 CLI Agent 排查'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _filteredOutput(_CommandEntry entry) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      return entry.output;
    }
    final matches = entry.output
        .split('\n')
        .where((line) => line.toLowerCase().contains(query))
        .toList(growable: false);
    return matches.join('\n');
  }

  static String _formatDuration(int ms) {
    if (ms >= 1000) {
      return '${(ms / 1000).toStringAsFixed(2)} s';
    }
    return '$ms ms';
  }

  static String _riskLabel(CommandRiskLevel level) {
    return switch (level) {
      CommandRiskLevel.safe => '只读',
      CommandRiskLevel.mutating => '变更',
      CommandRiskLevel.highRisk => '高危',
    };
  }

  static Color _riskColor(CommandRiskLevel level, LatchColors colors) {
    return switch (level) {
      CommandRiskLevel.safe => colors.info,
      CommandRiskLevel.mutating => colors.warning,
      CommandRiskLevel.highRisk => colors.danger,
    };
  }
}

class _ActionFormSheet extends StatefulWidget {
  const _ActionFormSheet({required this.action});

  final _ActionDeckItem action;

  @override
  State<_ActionFormSheet> createState() => _ActionFormSheetState();
}

class _ActionFormSheetState extends State<_ActionFormSheet> {
  static const Map<_ActionType, List<String>> _serviceOptions =
      <_ActionType, List<String>>{
        _ActionType.serviceLogs: <String>['nginx', 'docker', 'sshd'],
        _ActionType.restartService: <String>['nginx', 'docker', 'sshd'],
      };
  static const List<String> _paths = <String>['/', '/var', '/home'];

  late String _service;
  late String _path;
  double _lines = 100;

  @override
  void initState() {
    super.initState();
    _service = _serviceOptions[widget.action.type]?.first ?? 'nginx';
    _path = _paths.first;
  }

  String _buildCommand() {
    return switch (widget.action.type) {
      _ActionType.serviceLogs =>
        'journalctl -u $_service -n ${_lines.round()} --no-pager',
      _ActionType.diskUsage =>
        'du -xh --max-depth=1 $_path 2>/dev/null | sort -h | tail -n 10',
      _ActionType.listeningPorts => 'ss -tulpn',
      _ActionType.restartService => 'systemctl restart $_service',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final serviceOptions =
        _serviceOptions[widget.action.type] ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (serviceOptions.isNotEmpty) ...<Widget>[
          Text(
            widget.action.type == _ActionType.restartService ? '目标服务' : '服务名称',
            style: text.bodySmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: colors.surfaceRaised,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey<String>('action-service-dropdown'),
                value: _service,
                isExpanded: true,
                elevation: 0,
                dropdownColor: colors.floatingSurface,
                items: serviceOptions
                    .map(
                      (service) => DropdownMenuItem<String>(
                        value: service,
                        child: Text(
                          service,
                          style: AppTextStyles.mono(
                            size: 13,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _service = value);
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (widget.action.type == _ActionType.serviceLogs) ...<Widget>[
          Row(
            children: <Widget>[
              Text(
                '日志行数',
                style: text.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '${_lines.round()} 行',
                style: AppTextStyles.mono(size: 12, color: colors.textPrimary),
              ),
            ],
          ),
          Slider(
            key: const ValueKey<String>('action-lines-slider'),
            value: _lines,
            min: 20,
            max: 200,
            divisions: 9,
            onChanged: (value) => setState(() => _lines = value),
          ),
        ],
        if (widget.action.type == _ActionType.diskUsage) ...<Widget>[
          Text(
            '目标目录',
            style: text.bodySmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            children: _paths
                .map(
                  (path) => ChoiceChip(
                    label: Text(path),
                    selected: _path == path,
                    onSelected: (_) => setState(() => _path = path),
                  ),
                )
                .toList(growable: false),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (widget.action.type == _ActionType.listeningPorts)
          Text('读取当前监听中的 TCP / UDP 端口与进程信息。', style: text.bodyMedium),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '将执行',
          style: text.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: colors.codeBackground,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Text(
            _buildCommand(),
            style: AppTextStyles.mono(
              size: 12,
              color: colors.textPrimary,
              height: 1.45,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          key: const ValueKey<String>('action-run-button'),
          onPressed: () => Navigator.of(context).pop(_buildCommand()),
          child: const Text('执行'),
        ),
      ],
    );
  }
}

class _HighRiskConfirmSheet extends ConsumerStatefulWidget {
  const _HighRiskConfirmSheet({required this.command, required this.risk});

  final String command;
  final CommandRiskView risk;

  @override
  ConsumerState<_HighRiskConfirmSheet> createState() =>
      _HighRiskConfirmSheetState();
}

class _HighRiskConfirmSheetState extends ConsumerState<_HighRiskConfirmSheet> {
  bool _authenticating = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final policy = ref.watch(appPlatformPolicyProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.danger.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.warning_amber_rounded, color: colors.danger),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      widget.risk.reason,
                      style: text.bodyMedium?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.codeBackground,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Text(
                  widget.command,
                  style: AppTextStyles.mono(
                    size: 12.5,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SlideToConfirm(onConfirmed: () => Navigator.of(context).pop(true)),
        const SizedBox(height: AppSpacing.xs),
        OutlinedButton.icon(
          key: const ValueKey<String>('high-risk-biometric-button'),
          onPressed: _authenticating ? null : _confirmWithBiometrics,
          style: OutlinedButton.styleFrom(
            backgroundColor: colors.danger.withValues(alpha: 0.08),
            foregroundColor: colors.danger,
          ),
          icon: _authenticating
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: colors.danger,
                  ),
                )
              : const Icon(Icons.fingerprint_rounded, size: 19),
          label: Text(policy.biometricActionLabel),
        ),
      ],
    );
  }

  Future<void> _confirmWithBiometrics() async {
    setState(() => _authenticating = true);
    final policy = ref.read(appPlatformPolicyProvider);
    final authenticator = ref.read(biometricAuthenticatorProvider);
    final ok = await authenticator.authenticate(policy.biometricPrompt);
    if (!mounted) {
      return;
    }
    setState(() => _authenticating = false);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      final detail = authenticator is BiometricFailureMessage
          ? (authenticator as BiometricFailureMessage).lastFailureMessage
                ?.trim()
          : null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              detail == null || detail.isEmpty
                  ? policy.biometricFailureFallback
                  : detail,
            ),
          ),
        );
    }
  }
}

class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.onConfirmed,
    this.label = '滑动确认执行高危命令',
  });

  final VoidCallback onConfirmed;
  final String label;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> {
  double _progress = 0;
  bool _completed = false;

  void _update(double delta, double maxWidth) {
    if (_completed || maxWidth <= 0) {
      return;
    }
    final next = (_progress + delta).clamp(0.0, 1.0);
    setState(() => _progress = next.toDouble());
    if (_progress >= 1) {
      _completed = true;
      widget.onConfirmed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth;
        final thumbSize = 46.0;
        final travel = (trackWidth - thumbSize - 8).clamp(1.0, double.infinity);
        final left = 4 + travel * _progress;
        return Semantics(
          slider: true,
          label: widget.label,
          value: '${(_progress * 100).round()}%',
          child: GestureDetector(
            key: const ValueKey<String>('slide-to-confirm'),
            onHorizontalDragUpdate: (details) =>
                _update(details.delta.dx / travel, trackWidth),
            onHorizontalDragEnd: (_) {
              if (!_completed && _progress < 1) {
                setState(() => _progress = 0);
              }
            },
            child: Container(
              height: 54,
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  Center(
                    child: Text(
                      widget.label,
                      style: text.bodySmall?.copyWith(
                        color: colors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 30),
                    left: left,
                    top: 4,
                    bottom: 4,
                    child: Container(
                      width: thumbSize,
                      height: thumbSize,
                      decoration: BoxDecoration(
                        color: colors.danger,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.double_arrow_rounded,
                        color: colors.background,
                        size: 22,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

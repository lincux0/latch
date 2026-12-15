import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../../../core/gateway/gateway_providers.dart';
import '../../../core/gateway/host_console_gateway.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/skeleton_block.dart';
import '../../../widgets/surface_card.dart';
import '../../hosts/models/host_profile.dart';

const TerminalTheme _latchTerminalTheme = TerminalTheme(
  cursor: Color(0xFF5EEAD4),
  selection: Color(0x555EEAD4),
  foreground: Color(0xFFF3F6FA),
  background: Color(0xFF0E141C),
  black: Color(0xFF0B0F14),
  red: Color(0xFFF87171),
  green: Color(0xFF4ADE80),
  yellow: Color(0xFFFBBF24),
  blue: Color(0xFF60A5FA),
  magenta: Color(0xFFC084FC),
  cyan: Color(0xFF5EEAD4),
  white: Color(0xFFF3F6FA),
  brightBlack: Color(0xFF64748B),
  brightRed: Color(0xFFFCA5A5),
  brightGreen: Color(0xFF86EFAC),
  brightYellow: Color(0xFFFDE68A),
  brightBlue: Color(0xFF93C5FD),
  brightMagenta: Color(0xFFD8B4FE),
  brightCyan: Color(0xFF99F6E4),
  brightWhite: Color(0xFFFFFFFF),
  searchHitBackground: Color(0x66FBBF24),
  searchHitBackgroundCurrent: Color(0x99FBBF24),
  searchHitForeground: Color(0xFF0B0F14),
);

class AgentConsolePage extends ConsumerStatefulWidget {
  const AgentConsolePage({
    super.key,
    required this.host,
    required this.draftNotifier,
  });

  final HostProfile host;
  final ValueNotifier<String?> draftNotifier;

  @override
  ConsumerState<AgentConsolePage> createState() => _AgentConsolePageState();
}

class _AgentConsolePageState extends ConsumerState<AgentConsolePage> {
  static const int _virtualCols = 90;
  static const int _virtualRows = 30;

  late final Terminal _terminal;
  late final TerminalController _terminalController;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _feedScrollController = ScrollController();

  StreamSubscription<AgentEventView>? _agentSubscription;
  List<TmuxSessionView> _sessions = const <TmuxSessionView>[];
  List<AgentSessionView> _agentSessions = const <AgentSessionView>[];
  String? _selectedSession;
  bool _loadingSessions = true;
  bool _loadingAgentSessions = true;
  String? _agentSessionsError;
  bool _attaching = false;
  bool _assistView = true;
  String? _error;
  AgentPromptView? _prompt;
  final List<_AgentFeedItem> _feed = <_AgentFeedItem>[];

  @override
  void initState() {
    super.initState();
    _terminal = Terminal(maxLines: 2000, onOutput: _onTerminalOutput);
    _terminal.resize(_virtualCols, _virtualRows);
    _terminalController = TerminalController();
    _inputController.addListener(_onInputChanged);
    widget.draftNotifier.addListener(_applyDraft);
    unawaited(_bootstrap());
  }

  @override
  void didUpdateWidget(covariant AgentConsolePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftNotifier != widget.draftNotifier) {
      oldWidget.draftNotifier.removeListener(_applyDraft);
      widget.draftNotifier.addListener(_applyDraft);
    }
    if (oldWidget.host.id != widget.host.id) {
      unawaited(_bootstrap());
    }
  }

  @override
  void dispose() {
    widget.draftNotifier.removeListener(_applyDraft);
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _feedScrollController.dispose();
    _terminalController.dispose();
    _cancelAgentSubscription();
    super.dispose();
  }

  void _cancelAgentSubscription() {
    final subscription = _agentSubscription;
    _agentSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
  }

  void _onInputChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _applyDraft() {
    final draft = widget.draftNotifier.value;
    if (draft == null || draft.isEmpty) {
      return;
    }
    widget.draftNotifier.value = null;
    _inputController.text = draft;
    _inputController.selection = TextSelection.collapsed(offset: draft.length);
    if (mounted) {
      setState(() => _assistView = true);
    }
  }

  void _onTerminalOutput(String data) {
    unawaited(_sendRaw(utf8.encode(data)));
  }

  Future<void> _sendRaw(List<int> bytes) async {
    try {
      await ref
          .read(hostConsoleGatewayProvider)
          .sendAgentInput(widget.host.id, bytes, useBracketedPaste: false);
    } catch (error) {
      _showError('发送失败：$error');
    }
  }

  Future<void> _bootstrap() async {
    _cancelAgentSubscription();
    if (mounted) {
      setState(() {
        _loadingSessions = true;
        _loadingAgentSessions = true;
        _attaching = false;
        _error = null;
        _agentSessionsError = null;
        _selectedSession = null;
      });
    }
    final gateway = ref.read(hostConsoleGatewayProvider);
    final tmuxFuture = gateway.listTmuxSessions(widget.host.id);
    final agentFuture = gateway.listAgentSessions(widget.host.id);

    List<TmuxSessionView>? tmuxSessions;
    Object? tmuxError;
    try {
      tmuxSessions = await tmuxFuture;
    } catch (error) {
      tmuxError = error;
    }

    List<AgentSessionView> agentSessions = const <AgentSessionView>[];
    Object? agentError;
    try {
      agentSessions = await agentFuture;
    } catch (error) {
      agentError = error;
    }

    if (tmuxError == null && tmuxSessions != null && tmuxSessions.isEmpty) {
      try {
        final created = await gateway.ensureTmuxSession(
          widget.host.id,
          'latch-agent',
          '',
        );
        tmuxSessions = <TmuxSessionView>[created];
      } catch (error) {
        tmuxError = error;
      }
    }

    if (!mounted) {
      return;
    }
    if (tmuxError != null || tmuxSessions == null) {
      setState(() {
        _loadingSessions = false;
        _loadingAgentSessions = false;
        _agentSessions = agentSessions;
        _agentSessionsError = agentError?.toString();
        _error = tmuxError?.toString() ?? '加载 tmux 会话失败';
      });
      return;
    }
    setState(() {
      _sessions = tmuxSessions!;
      _agentSessions = agentSessions;
      _agentSessionsError = agentError?.toString();
      _loadingSessions = false;
      _loadingAgentSessions = false;
    });
    await _attachSession(tmuxSessions.first.name);
  }

  Future<void> _openOpencodeSessions() async {
    final selected = await AppBottomSheet.show<AgentSessionView>(
      context: context,
      title: 'OpenCode 会话',
      subtitle: _agentSessionsError != null
          ? '探测失败：$_agentSessionsError'
          : '检测到 ${_agentSessions.length} 个会话',
      child: _OpencodeSessionSheet(sessions: _agentSessions),
    );
    if (selected == null || !mounted) {
      return;
    }
    await _openAgentSession(selected);
  }

  Future<void> _openAgentSession(AgentSessionView session) async {
    final gateway = ref.read(hostConsoleGatewayProvider);
    try {
      final tmux = await gateway.ensureOpencodeTmuxSession(
        widget.host.id,
        session.id,
        directory: session.directory,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        if (!_sessions.any((candidate) => candidate.name == tmux.name)) {
          _sessions = <TmuxSessionView>[..._sessions, tmux];
        }
      });
      await _attachSession(tmux.name);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _attaching = false);
      _showError('打开 OpenCode 会话失败：$error');
    }
  }

  Future<void> _attachSession(String sessionName) async {
    _cancelAgentSubscription();
    if (mounted) {
      setState(() {
        _selectedSession = sessionName;
        _attaching = true;
        _error = null;
        _prompt = null;
        _feed.clear();
      });
    }
    _terminal.write('\x1b[2J\x1b[H');

    final gateway = ref.read(hostConsoleGatewayProvider);
    try {
      final subscription = gateway
          .attachAgentTmux(
            widget.host.id,
            sessionName,
            cols: _virtualCols,
            rows: _virtualRows,
          )
          .listen(
            _onAgentEvent,
            onError: (Object error) {
              if (mounted) {
                setState(() {
                  _error = error.toString();
                  _attaching = false;
                });
              }
            },
          );
      if (!mounted) {
        await subscription.cancel();
        return;
      }
      _agentSubscription = subscription;
      setState(() => _attaching = false);
      unawaited(
        gateway
            .resizeAgentPty(widget.host.id, _virtualCols, _virtualRows)
            .catchError((Object _) {}),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _attaching = false;
        _error = error.toString();
      });
    }
  }

  void _onAgentEvent(AgentEventView event) {
    if (!mounted) {
      return;
    }
    switch (event.kind) {
      case AgentEventKind.rawPtyChunk:
        _terminal.write(utf8.decode(event.rawBytes, allowMalformed: true));
        break;
      case AgentEventKind.promptDetected:
        setState(() {
          _prompt = AgentPromptView(
            promptType: event.promptType ?? 'confirm',
            summary: event.summary ?? 'Agent 请求确认',
          );
        });
        break;
      case AgentEventKind.promptCleared:
        setState(() => _prompt = null);
        break;
      case AgentEventKind.outputSummary:
        final summary = event.summary ?? '';
        final diff = event.diff ?? '';
        setState(() {
          _feed.add(_AgentFeedItem.summary(summary: summary, diff: diff));
          if (_feed.length > 40) {
            _feed.removeAt(0);
          }
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_feedScrollController.hasClients) {
            _feedScrollController.animateTo(
              _feedScrollController.position.maxScrollExtent,
              duration: AppMotion.fast,
              curve: AppMotion.curve,
            );
          }
        });
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return Column(
      children: <Widget>[
        _buildTopBar(context),
        if (_error != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: colors.danger.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: colors.danger.withValues(alpha: 0.35)),
            ),
            child: Text(
              _error!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.latchText.bodySmall?.copyWith(
                color: colors.danger,
              ),
            ),
          ),
        Expanded(
          child: _assistView
              ? _buildAssistView(context)
              : _buildTerminalView(context),
        ),
        if (_prompt != null) _buildApprovalBar(context, _prompt!),
        if (!_assistView) _buildShortcutBar(context),
        _buildInputDock(context),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: _loadingSessions
                      ? const Align(
                          alignment: Alignment.centerLeft,
                          child: SkeletonBlock(
                            width: 140,
                            height: 30,
                            radius: 999,
                          ),
                        )
                      : _sessions.isEmpty
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: Text('暂无 tmux 会话', style: text.bodySmall),
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _sessions.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: AppSpacing.xs),
                          itemBuilder: (context, index) {
                            final session = _sessions[index];
                            final selected = session.name == _selectedSession;
                            return Center(
                              child: ChoiceChip(
                                key: ValueKey<String>(
                                  'tmux-session-${session.name}',
                                ),
                                label: Text(
                                  session.name,
                                  style: AppTextStyles.mono(
                                    size: 12,
                                    color: selected
                                        ? colors.accent
                                        : colors.textSecondary,
                                  ),
                                ),
                                selected: selected,
                                showCheckmark: false,
                                selectedColor: colors.accentSoft,
                                backgroundColor: colors.surface,
                                side: BorderSide(
                                  color: selected
                                      ? colors.accent.withValues(alpha: 0.4)
                                      : colors.border,
                                ),
                                onSelected: (_) {
                                  if (!selected && !_attaching) {
                                    unawaited(_attachSession(session.name));
                                  }
                                },
                              ),
                            );
                          },
                        ),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('agent-refresh-sessions'),
                tooltip: '刷新会话',
                onPressed: _attaching || _loadingSessions ? null : _bootstrap,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Row(
            children: <Widget>[
              Expanded(
                child: SegmentedButton<bool>(
                  key: const ValueKey<String>('agent-view-segmented'),
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle: WidgetStatePropertyAll(text.labelLarge),
                  ),
                  segments: const <ButtonSegment<bool>>[
                    ButtonSegment<bool>(
                      value: true,
                      label: Text(
                        '辅助视图',
                        key: ValueKey<String>('agent-tab-assist'),
                      ),
                      icon: Icon(Icons.view_agenda_outlined, size: 16),
                    ),
                    ButtonSegment<bool>(
                      value: false,
                      label: Text(
                        '原始终端',
                        key: ValueKey<String>('agent-tab-terminal'),
                      ),
                      icon: Icon(Icons.terminal_rounded, size: 16),
                    ),
                  ],
                  selected: <bool>{_assistView},
                  onSelectionChanged: (selection) {
                    setState(() => _assistView = selection.first);
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              TextButton.icon(
                key: const ValueKey<String>('agent-opencode-sessions-button'),
                onPressed: _loadingAgentSessions ? null : _openOpencodeSessions,
                icon: _loadingAgentSessions
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.forum_outlined, size: 17),
                label: Text('OpenCode ${_agentSessions.length}'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  minimumSize: const Size(0, 40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: text.labelLarge,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAssistView(BuildContext context) {
    if (_feed.isEmpty) {
      return EmptyState(
        icon: Icons.smart_toy_outlined,
        title: _attaching ? '正在附着 tmux 会话…' : '等待 Agent 输出',
        message: '输出摘要、代码 Diff 与用户输入会以事件卡片展示在这里；检测到审批请求时会在输入框上方浮出快捷操作条。',
      );
    }
    return ListView.separated(
      controller: _feedScrollController,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      itemCount: _feed.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final item = _feed[index];
        return switch (item.type) {
          _AgentFeedType.user => _UserBubble(text: item.text),
          _AgentFeedType.summary => _SummaryCard(
            summary: item.text,
            diff: item.diff,
          ),
        };
      },
    );
  }

  Widget _buildTerminalView(BuildContext context) {
    final colors = context.latchColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final virtualWidth = _virtualCols * 7.4 * textScale.clamp(0.9, 1.4);
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.codeBackground,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: SizedBox(
              width: virtualWidth,
              height: (constraints.maxHeight - AppSpacing.md).clamp(
                1.0,
                double.infinity,
              ),
              child: TerminalView(
                _terminal,
                controller: _terminalController,
                theme: _latchTerminalTheme,
                textStyle: _terminalTextStyle(),
                autoResize: false,
                backgroundOpacity: 0,
                padding: EdgeInsets.zero,
                readOnly: false,
                keyboardAppearance: Theme.of(context).brightness,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildApprovalBar(BuildContext context, AgentPromptView prompt) {
    final colors = context.latchColors;
    final text = context.latchText;
    return Container(
      key: const ValueKey<String>('agent-approval-bar'),
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: colors.warning.withValues(alpha: 0.5)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: colors.overlay.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.verified_outlined, size: 18, color: colors.warning),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '检测到审批请求 · ${prompt.promptType}',
                      style: text.bodySmall?.copyWith(
                        color: colors.warning,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      prompt.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton(
                  key: const ValueKey<String>('agent-approve-button'),
                  onPressed: () => _respondPrompt('approve'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.success,
                    foregroundColor: colors.background,
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('批准'),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey<String>('agent-reject-button'),
                  onPressed: () => _respondPrompt('reject'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('拒绝'),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey<String>('agent-terminate-button'),
                  onPressed: () => _respondPrompt('terminate'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.danger,
                    side: BorderSide(
                      color: colors.danger.withValues(alpha: 0.5),
                    ),
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('终止'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildShortcutBar(BuildContext context) {
    final colors = context.latchColors;
    final entries = <(String, String, List<int>)>[
      ('esc', 'Esc', <int>[0x1b]),
      ('ctrl-c', '^C', <int>[0x03]),
      ('tab', 'Tab', <int>[0x09]),
      ('shift-tab', '⇧Tab', <int>[0x1b, 0x5b, 0x5a]),
      ('up', '↑', <int>[0x1b, 0x5b, 0x41]),
      ('down', '↓', <int>[0x1b, 0x5b, 0x42]),
      ('left', '←', <int>[0x1b, 0x5b, 0x44]),
      ('right', '→', <int>[0x1b, 0x5b, 0x43]),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: colors.surface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: <Widget>[
                for (final entry in entries)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: TextButton(
                        key: ValueKey<String>('shortcut-${entry.$1}'),
                        onPressed: () => _sendRaw(entry.$3),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.textPrimary,
                          minimumSize: const Size(0, 36),
                          padding: EdgeInsets.zero,
                          textStyle: AppTextStyles.mono(
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: BorderSide(color: colors.border),
                          ),
                        ),
                        child: Text(entry.$2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInputDock(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final hasText = _inputController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: colors.codeBackground,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  border: Border.all(color: colors.border),
                ),
                child: TextField(
                  key: const ValueKey<String>('agent-input-field'),
                  controller: _inputController,
                  minLines: 1,
                  maxLines: 5,
                  keyboardType: TextInputType.multiline,
                  style: text.bodyLarge?.copyWith(
                    color: colors.textPrimary,
                    height: 1.35,
                  ),
                  decoration: InputDecoration(
                    hintText: '输入指令或消息…',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 11,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xxs),
            AnimatedOpacity(
              duration: AppMotion.fast,
              opacity: hasText ? 1 : 0.4,
              child: IconButton(
                key: const ValueKey<String>('agent-clear-button'),
                tooltip: '清空输入',
                onPressed: hasText
                    ? () {
                        _inputController.clear();
                      }
                    : null,
                icon: const Icon(Icons.backspace_outlined, size: 20),
              ),
            ),
            IconButton(
              key: const ValueKey<String>('agent-paste-button'),
              tooltip: '粘贴',
              onPressed: _pasteFromClipboard,
              icon: const Icon(Icons.content_paste_rounded, size: 20),
            ),
            AnimatedScale(
              duration: AppMotion.fast,
              curve: AppMotion.curve,
              scale: hasText ? 1 : 0.94,
              child: SizedBox(
                width: 44,
                height: 44,
                child: FilledButton(
                  key: const ValueKey<String>('agent-send-button'),
                  onPressed: hasText ? _sendUserInput : null,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                  ),
                  child: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text;
    if (text == null || !mounted) {
      return;
    }
    _inputController.text = text;
    _inputController.selection = TextSelection.collapsed(offset: text.length);
  }

  Future<void> _sendUserInput() async {
    final text = _inputController.text;
    if (text.trim().isEmpty) {
      return;
    }
    final gateway = ref.read(hostConsoleGatewayProvider);
    setState(() {
      _feed.add(_AgentFeedItem.user(text));
      _inputController.clear();
    });
    try {
      await gateway.sendAgentInput(
        widget.host.id,
        utf8.encode(text),
        useBracketedPaste: true,
      );
    } catch (error) {
      _showError('发送失败：$error');
    }
  }

  Future<void> _respondPrompt(String action) async {
    final gateway = ref.read(hostConsoleGatewayProvider);
    final bytes = switch (action) {
      'approve' => utf8.encode('y\r'),
      'reject' => utf8.encode('n\r'),
      _ => <int>[0x03],
    };
    try {
      await gateway.sendAgentInput(
        widget.host.id,
        bytes,
        useBracketedPaste: false,
      );
      if (mounted) {
        setState(() => _prompt = null);
      }
    } catch (error) {
      _showError('审批发送失败：$error');
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _OpencodeSessionSheet extends StatefulWidget {
  const _OpencodeSessionSheet({required this.sessions});

  final List<AgentSessionView> sessions;

  @override
  State<_OpencodeSessionSheet> createState() => _OpencodeSessionSheetState();
}

class _OpencodeSessionSheetState extends State<_OpencodeSessionSheet> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<AgentSessionView> get _filtered {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      return widget.sessions;
    }
    return widget.sessions
        .where(
          (session) =>
              session.title.toLowerCase().contains(query) ||
              session.id.toLowerCase().contains(query) ||
              session.directory.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  static String _formatUpdatedAt(int ms) {
    if (ms <= 0) {
      return '';
    }
    final time = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    if (widget.sessions.isEmpty) {
      return Text(
        '未检测到 OpenCode 会话。\n请确认 VPS 已安装 opencode（如 ~/.opencode/bin/opencode）并创建过会话，然后返回点击右上角刷新。',
        key: const ValueKey<String>('opencode-sessions-empty'),
        style: text.bodyMedium?.copyWith(color: colors.textSecondary),
      );
    }
    final sessions = _filtered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const ValueKey<String>('opencode-session-search'),
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          style: text.bodyMedium?.copyWith(color: colors.textPrimary),
          decoration: const InputDecoration(
            isDense: true,
            hintText: '搜索会话标题、ID 或目录…',
            prefixIcon: Icon(Icons.search_rounded, size: 18),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Text('没有匹配的会话', style: text.bodySmall),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: sessions.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: colors.border),
              itemBuilder: (context, index) {
                final session = sessions[index];
                final updated = _formatUpdatedAt(session.updatedAtMs);
                return Material(
                  color: Colors.transparent,
                  child: ListTile(
                    key: ValueKey<String>('opencode-session-${session.id}'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xxs,
                      vertical: AppSpacing.xxs,
                    ),
                    title: Text(
                      session.title.isEmpty ? session.id : session.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(fontSize: 14),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (session.directory.isNotEmpty)
                          Text(
                            session.directory,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.mono(
                              size: 11,
                              color: colors.textSecondary,
                            ),
                          ),
                        Text(
                          updated.isEmpty
                              ? session.id
                              : '${session.id} · $updated',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.mono(
                            size: 10.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => Navigator.of(context).pop(session),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

TerminalStyle _terminalTextStyle() {
  return const TerminalStyle(
    fontSize: 12,
    height: 1.25,
    fontFamily: 'monospace',
    fontFamilyFallback: AppTextStyles.monoFallback,
  );
}

enum _AgentFeedType { user, summary }

class _AgentFeedItem {
  _AgentFeedItem.user(this.text) : type = _AgentFeedType.user, diff = '';

  _AgentFeedItem.summary({required String summary, required this.diff})
    : type = _AgentFeedType.summary,
      text = summary;

  final _AgentFeedType type;
  final String text;
  final String diff;
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final textTheme = context.latchText;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppRadii.card),
              topRight: Radius.circular(AppRadii.card),
              bottomLeft: Radius.circular(AppRadii.card),
              bottomRight: Radius.circular(4),
            ),
            border: Border.all(color: colors.accent.withValues(alpha: 0.28)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '你',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              SelectableText(
                text,
                style: textTheme.bodyLarge?.copyWith(
                  color: colors.textPrimary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary, required this.diff});

  final String summary;
  final String diff;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final textTheme = context.latchText;
    return SurfaceCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome_rounded, size: 16, color: colors.accent),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Agent 更新',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (summary.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              summary,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textPrimary,
                height: 1.45,
              ),
            ),
          ],
          if (diff.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            _DiffBlock(diff: diff),
          ],
        ],
      ),
    );
  }
}

class _DiffBlock extends StatelessWidget {
  const _DiffBlock({required this.diff});

  final String diff;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final lines = diff.split('\n');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: colors.codeBackground,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.border),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (final line in lines)
              Container(
                color: line.startsWith('+')
                    ? colors.success.withValues(alpha: 0.12)
                    : line.startsWith('-')
                    ? colors.danger.withValues(alpha: 0.12)
                    : Colors.transparent,
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Text(
                  line.isEmpty ? ' ' : line,
                  style: AppTextStyles.mono(
                    size: 11.5,
                    color: line.startsWith('+')
                        ? colors.success
                        : line.startsWith('-')
                        ? colors.danger
                        : line.startsWith('@')
                        ? colors.info
                        : colors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

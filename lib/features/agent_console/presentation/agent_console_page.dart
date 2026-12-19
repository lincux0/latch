import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/gateway/gateway_providers.dart';
import '../../../core/gateway/host_console_gateway.dart';
import '../../../core/platform/app_platform_policy.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/blurred_edge_fade.dart';
import '../../../widgets/console_input_bar.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/empty_state.dart';
import '../../hosts/models/host_connection.dart';
import '../../hosts/models/host_profile.dart';
import '../../hosts/state/host_controllers.dart';
import '../data/agent_last_viewed_store.dart';
import '../models/agent_cli.dart';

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

  late final HostConsoleGateway _gateway;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _conversationScrollController = ScrollController();

  StreamSubscription<AgentEventView>? _agentSubscription;
  int _selectionGeneration = 0;
  String? _attachmentId;
  int _attachmentSequence = 0;
  bool _attached = false;
  bool _waitingForReattach = false;
  bool _autoReattachAvailable = true;
  AgentCli _selectedAgent = AgentCli.opencode;
  List<AgentSessionView> _agentSessions = const <AgentSessionView>[];
  List<AgentConversationMessageView> _conversation =
      const <AgentConversationMessageView>[];
  AgentSessionView? _activeAgentSession;
  Timer? _conversationRefreshTimer;
  bool _loadingSessions = true;
  bool _loadingConversation = false;
  String? _agentSessionsError;
  String? _conversationError;
  bool _attaching = false;
  String? _sendInFlightAttachmentId;
  String? _error;
  AgentPromptView? _prompt;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _gateway = ref.read(hostConsoleGatewayProvider);
    _inputController.addListener(_onInputChanged);
    widget.draftNotifier.addListener(_applyDraft);
    _lifecycleListener = AppLifecycleListener(
      onResume: () => unawaited(_handleAppResume()),
    );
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
    _selectionGeneration++;
    _lifecycleListener.dispose();
    widget.draftNotifier.removeListener(_applyDraft);
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _conversationRefreshTimer?.cancel();
    _conversationScrollController.dispose();
    final attachmentId = _attachmentId;
    _attachmentId = null;
    _attached = false;
    _waitingForReattach = false;
    if (attachmentId != null) {
      unawaited(
        _gateway
            .detachAgentTmux(widget.host.id, attachmentId)
            .catchError((Object _) {}),
      );
    }
    _cancelAgentSubscription();
    super.dispose();
  }

  bool get _canSendInput =>
      mounted &&
      _attached &&
      _attachmentId != null &&
      _activeAgentSession != null &&
      !_attaching &&
      !_waitingForReattach;

  bool get _hasPendingSend =>
      _attachmentId != null && _sendInFlightAttachmentId == _attachmentId;

  bool get _canSubmitInput => _canSendInput && !_hasPendingSend;

  bool _isCurrent(int generation) =>
      mounted && generation == _selectionGeneration;

  void _cancelAgentSubscription() {
    final subscription = _agentSubscription;
    _agentSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
  }

  Future<void> _invalidateAttachment() async {
    final attachmentId = _attachmentId;
    _attachmentId = null;
    _attached = false;
    _waitingForReattach = false;
    _cancelAgentSubscription();
    if (attachmentId != null) {
      try {
        await ref
            .read(hostConsoleGatewayProvider)
            .detachAgentTmux(widget.host.id, attachmentId);
      } catch (_) {}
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
  }

  Future<void> _bootstrap() async {
    final generation = ++_selectionGeneration;
    _cancelAgentSubscription();
    _conversationRefreshTimer?.cancel();
    if (mounted) {
      setState(() {
        _loadingSessions = true;
        _attaching = false;
        _attached = false;
        _waitingForReattach = false;
        _error = null;
        _agentSessionsError = null;
        _agentSessions = const <AgentSessionView>[];
        _activeAgentSession = null;
        _conversation = const <AgentConversationMessageView>[];
        _loadingConversation = false;
        _conversationError = null;
        _prompt = null;
      });
    }
    await _invalidateAttachment();
    if (!_isCurrent(generation)) {
      return;
    }
    AgentLastViewed? lastViewed;
    try {
      lastViewed = await ref
          .read(agentLastViewedStoreProvider)
          .load(widget.host.id);
    } catch (_) {
      // Fall back to the default agent when preferences are unavailable.
    }
    if (!_isCurrent(generation)) {
      return;
    }
    final agent = AgentCli.fromId(lastViewed?.source);
    await _loadAgentInternal(
      agent,
      preferredSessionId: lastViewed?.sessionId,
      generation: generation,
    );
  }

  Future<void> _refreshSessions() async {
    if (_loadingSessions || _attaching) {
      return;
    }
    final generation = _selectionGeneration;
    if (mounted) {
      setState(() {
        _loadingSessions = true;
        _agentSessionsError = null;
        _conversationError = null;
      });
    }
    await _loadAgentInternal(
      _selectedAgent,
      preferredSessionId: _activeAgentSession?.id,
      generation: generation,
    );
  }

  Future<void> _selectAgent(AgentCli agent) async {
    final generation = ++_selectionGeneration;
    _cancelAgentSubscription();
    _conversationRefreshTimer?.cancel();
    if (mounted) {
      setState(() {
        _selectedAgent = agent;
        _loadingSessions = true;
        _attaching = false;
        _attached = false;
        _waitingForReattach = false;
        _error = null;
        _agentSessionsError = null;
        _agentSessions = const <AgentSessionView>[];
        _activeAgentSession = null;
        _conversation = const <AgentConversationMessageView>[];
        _loadingConversation = false;
        _conversationError = null;
        _prompt = null;
      });
    }
    await _invalidateAttachment();
    if (!_isCurrent(generation)) {
      return;
    }
    await _loadAgentInternal(agent, generation: generation);
  }

  Future<void> _loadAgentInternal(
    AgentCli agent, {
    String? preferredSessionId,
    required int generation,
  }) async {
    if (!_isCurrent(generation)) {
      return;
    }
    if (mounted) {
      setState(() {
        _selectedAgent = agent;
        _loadingSessions = true;
        _error = null;
        _agentSessionsError = null;
      });
    }
    final gateway = ref.read(hostConsoleGatewayProvider);
    List<AgentSessionView> sessions = const <AgentSessionView>[];
    Object? loadError;
    try {
      sessions = await gateway.listAgentSessions(
        widget.host.id,
        source: agent.id,
      );
    } catch (error) {
      loadError = error;
    }
    if (!_isCurrent(generation)) {
      return;
    }
    if (loadError != null) {
      if (mounted) {
        setState(() {
          _agentSessionsError = loadError.toString();
          _loadingSessions = false;
        });
      }
      return;
    }
    AgentSessionView? selected;
    if (preferredSessionId != null) {
      for (final session in sessions) {
        if (session.id == preferredSessionId) {
          selected = session;
          break;
        }
      }
    }
    selected ??= sessions.isNotEmpty ? sessions.first : null;
    setState(() {
      _agentSessions = sessions;
      _agentSessionsError = null;
      _loadingSessions = false;
    });
    if (selected == null) {
      if (mounted) {
        setState(() {
          _activeAgentSession = null;
          _conversation = const <AgentConversationMessageView>[];
          _conversationError = null;
          _loadingConversation = false;
          _prompt = null;
          _attaching = false;
          _attached = false;
          _waitingForReattach = false;
        });
      }
      await _invalidateAttachment();
      try {
        await ref
            .read(agentLastViewedStoreProvider)
            .save(widget.host.id, AgentLastViewed(source: agent.id));
      } catch (_) {}
      return;
    }
    if (!_isCurrent(generation)) {
      return;
    }
    await _openAgentSession(selected);
  }

  Future<void> _openSessionPicker() async {
    if (_loadingSessions) {
      return;
    }
    final selected = await AppBottomSheet.show<AgentSessionView>(
      context: context,
      title: '${_selectedAgent.label} 会话',
      subtitle: _agentSessionsError != null
          ? '探测失败：$_agentSessionsError'
          : '检测到 ${_agentSessions.length} 个会话',
      child: _AgentSessionSheet(
        sessions: _agentSessions,
        agentLabel: _selectedAgent.label,
      ),
    );
    if (selected == null || !mounted) {
      return;
    }
    if (selected.id == _activeAgentSession?.id) {
      return;
    }
    await _openAgentSession(selected);
  }

  Future<void> _openAgentSession(AgentSessionView session) async {
    final generation = ++_selectionGeneration;
    _cancelAgentSubscription();
    _conversationRefreshTimer?.cancel();
    if (mounted) {
      setState(() {
        _activeAgentSession = session;
        _attaching = true;
        _attached = false;
        _waitingForReattach = false;
        _autoReattachAvailable = true;
        _error = null;
        _prompt = null;
        _conversation = const <AgentConversationMessageView>[];
        _conversationError = null;
        _loadingConversation = true;
      });
    }
    await _invalidateAttachment();
    if (!_isCurrent(generation)) {
      return;
    }
    await _attachSession(
      session,
      generation: generation,
      resetConversation: true,
    );
  }

  Future<void> _attachSession(
    AgentSessionView session, {
    required int generation,
    required bool resetConversation,
  }) async {
    final gateway = ref.read(hostConsoleGatewayProvider);
    try {
      final tmux = await gateway.ensureAgentTmuxSession(
        widget.host.id,
        session.source,
        session.id,
        directory: session.directory,
      );
      if (!_isCurrent(generation)) {
        return;
      }
      if (resetConversation) {
        try {
          await ref
              .read(agentLastViewedStoreProvider)
              .save(
                widget.host.id,
                AgentLastViewed(source: session.source, sessionId: session.id),
              );
        } catch (_) {}
        if (!_isCurrent(generation)) {
          return;
        }
      }
      final attachmentId =
          'agent-${DateTime.now().microsecondsSinceEpoch}-${++_attachmentSequence}';
      if (mounted) {
        setState(() {
          _attachmentId = attachmentId;
          _attaching = true;
          _attached = false;
          _waitingForReattach = false;
          _prompt = null;
          _error = null;
        });
      }
      final subscription = gateway
          .attachAgentTmux(
            widget.host.id,
            attachmentId,
            tmux.name,
            cols: _virtualCols,
            rows: _virtualRows,
          )
          .listen(
            (event) => _onAgentEvent(event, generation, attachmentId),
            onError: (Object error) =>
                _onAttachmentError(error, generation, attachmentId),
            onDone: () => _onAttachmentDone(generation, attachmentId),
            cancelOnError: true,
          );
      if (!_isCurrent(generation) || _attachmentId != attachmentId) {
        unawaited(subscription.cancel());
        return;
      }
      _agentSubscription = subscription;
    } catch (error) {
      if (!_isCurrent(generation)) {
        return;
      }
      if (mounted) {
        setState(() {
          _attaching = false;
          _attached = false;
          _waitingForReattach = false;
          _loadingConversation = false;
          _error = resetConversation
              ? '打开 ${_selectedAgent.label} 会话失败：$error'
              : '重新附着会话失败：$error';
        });
      }
    }
  }

  void _onAttachmentError(Object error, int generation, String attachmentId) {
    if (!_isCurrent(generation) || _attachmentId != attachmentId) {
      return;
    }
    final subscription = _agentSubscription;
    _agentSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    _attachmentId = null;
    _attached = false;
    _attaching = false;
    _waitingForReattach = false;
    if (mounted) {
      setState(() {
        _prompt = null;
        _error = 'Agent 附着失败：$error';
      });
    }
  }

  void _onAttachmentDone(int generation, String attachmentId) {
    if (!_isCurrent(generation) || _attachmentId != attachmentId) {
      return;
    }
    _agentSubscription = null;
    _attachmentId = null;
    if (mounted) {
      setState(() {
        _attached = false;
        _attaching = false;
        _prompt = null;
        _waitingForReattach = _activeAgentSession != null;
        _error = _waitingForReattach ? '连接已中断，等待恢复后重新附着当前会话' : null;
      });
    }
    if (_waitingForReattach &&
        _autoReattachAvailable &&
        ref.read(hostConnectionProvider)[widget.host.id]?.status.phase ==
            HostConnectionPhase.connected) {
      unawaited(_reattachWaitingSession());
    }
  }

  Future<void> _handleAppResume() async {
    if (!mounted || !ref.read(appSettingsProvider).backgroundKeepAlive) {
      return;
    }
    if (_activeAgentSession == null ||
        (_attached && _attachmentId != null) ||
        _attaching) {
      return;
    }
    final generation = _selectionGeneration;
    // Resume reconnect first so we do not attach to a stale SSH session.
    await ref.read(hostConnectionProvider.notifier).reconnectActiveHosts();
    if (!mounted || generation != _selectionGeneration) {
      return;
    }
    if (!ref.read(appSettingsProvider).backgroundKeepAlive) {
      return;
    }
    if (_activeAgentSession == null ||
        (_attached && _attachmentId != null) ||
        _attaching) {
      return;
    }
    final phase = ref
        .read(hostConnectionProvider)[widget.host.id]
        ?.status
        .phase;
    if (phase != HostConnectionPhase.connected) {
      if (mounted) {
        setState(() {
          _autoReattachAvailable = true;
          _waitingForReattach = true;
          _error = '连接已中断，等待恢复后重新附着当前会话';
        });
      }
      return;
    }
    setState(() {
      _autoReattachAvailable = true;
      _waitingForReattach = true;
    });
    await _reattachWaitingSession();
  }

  Future<void> _retryAttachCurrentSession() async {
    final session = _activeAgentSession;
    if (session == null || _attaching) {
      return;
    }
    final generation = _selectionGeneration;
    setState(() {
      _attaching = true;
      _attached = false;
      _waitingForReattach = false;
      _error = null;
      _prompt = null;
    });
    await _invalidateAttachment();
    if (!_isCurrent(generation)) {
      return;
    }
    await _attachSession(
      session,
      generation: generation,
      resetConversation: false,
    );
  }

  Future<void> _reattachWaitingSession() async {
    if (!mounted ||
        !_waitingForReattach ||
        !_autoReattachAvailable ||
        _attaching ||
        _attached) {
      return;
    }
    final session = _activeAgentSession;
    if (session == null) {
      return;
    }
    final generation = _selectionGeneration;
    setState(() {
      _waitingForReattach = false;
      _autoReattachAvailable = false;
      _attaching = true;
      _error = null;
      _prompt = null;
    });
    _cancelAgentSubscription();
    await _attachSession(
      session,
      generation: generation,
      resetConversation: false,
    );
  }

  Future<void> _loadConversation(
    AgentSessionView session, {
    bool silent = false,
    int? generation,
  }) async {
    final gateway = ref.read(hostConsoleGatewayProvider);
    if (!silent && mounted) {
      setState(() {
        _loadingConversation = true;
        _conversationError = null;
      });
    }
    try {
      final messages = await gateway.loadAgentConversation(
        widget.host.id,
        session.id,
        source: session.source,
      );
      if (!mounted ||
          _activeAgentSession?.id != session.id ||
          (generation != null && !_isCurrent(generation))) {
        return;
      }
      setState(() {
        _conversation = messages;
        _loadingConversation = false;
        _conversationError = null;
      });
      _scrollConversationToBottom();
    } catch (error) {
      if (!mounted ||
          _activeAgentSession?.id != session.id ||
          (generation != null && !_isCurrent(generation))) {
        return;
      }
      setState(() {
        _loadingConversation = false;
        _conversationError = error.toString();
      });
    }
  }

  void _scheduleConversationRefresh({
    Duration delay = const Duration(milliseconds: 450),
  }) {
    final session = _activeAgentSession;
    if (session == null) {
      return;
    }
    final generation = _selectionGeneration;
    _conversationRefreshTimer?.cancel();
    _conversationRefreshTimer = Timer(delay, () {
      if (!_isCurrent(generation)) {
        return;
      }
      final current = _activeAgentSession;
      if (current == null || current.id != session.id) {
        return;
      }
      unawaited(
        _loadConversation(current, silent: true, generation: generation),
      );
    });
  }

  void _scrollConversationToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_conversationScrollController.hasClients) {
        return;
      }
      _conversationScrollController.jumpTo(
        _conversationScrollController.position.maxScrollExtent,
      );
    });
  }

  void _onAgentEvent(
    AgentEventView event,
    int generation,
    String attachmentId,
  ) {
    if (!_isCurrent(generation) || _attachmentId != attachmentId) {
      return;
    }
    switch (event.kind) {
      case AgentEventKind.attached:
        if (_attached) {
          return;
        }
        setState(() {
          _attached = true;
          _attaching = false;
          _waitingForReattach = false;
          _error = null;
        });
        unawaited(
          ref
              .read(hostConsoleGatewayProvider)
              .resizeAgentPty(
                widget.host.id,
                attachmentId,
                _virtualCols,
                _virtualRows,
              )
              .catchError((Object _) {}),
        );
        final session = _activeAgentSession;
        if (session != null) {
          unawaited(
            _loadConversation(
              session,
              silent: _conversation.isNotEmpty,
              generation: generation,
            ),
          );
        }
        break;
      case AgentEventKind.rawPtyChunk:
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
        if (_activeAgentSession != null) {
          _scheduleConversationRefresh();
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    ref.listen<HostRuntime?>(
      hostConnectionProvider.select((runtimes) => runtimes[widget.host.id]),
      (previous, next) {
        if (next?.status.phase == HostConnectionPhase.connected &&
            previous?.status.phase != HostConnectionPhase.connected) {
          _autoReattachAvailable = true;
          if (_waitingForReattach && !_attaching) {
            unawaited(_reattachWaitingSession());
          }
        }
      },
    );
    final showWorkProcess = ref.watch(
      appSettingsProvider.select((settings) => settings.showAgentWorkProcess),
    );
    final collapseWorkProcess = ref.watch(
      appSettingsProvider.select(
        (settings) => settings.collapseAgentWorkProcess,
      ),
    );
    final liquidGlass = ref.watch(
      appSettingsProvider.select((settings) => settings.liquidGlass),
    );
    final policy = ref.watch(appPlatformPolicyProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxHeight.isFinite && constraints.maxHeight < 420;
        final hideTopBar =
            constraints.maxHeight.isFinite && constraints.maxHeight < 200;
        final wide =
            policy.wideLayout &&
            MediaQuery.sizeOf(context).width >= kDesktopLayoutBreakpoint;
        final desktop = wide && constraints.maxWidth >= 560;
        final sideInset = desktop
            ? ((constraints.maxWidth - 980) / 2).clamp(0.0, 400.0).toDouble()
            : 0.0;
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        final promptInset = _prompt == null ? 0.0 : (compact ? 56.0 : 140.0);
        final contentBottomPadding =
            bottomInset + (desktop ? 96 : 80) + promptInset;
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: sideInset),
                child: Column(
                children: <Widget>[
                  if (!hideTopBar)
                    compact
                        ? _buildCompactTopBar(context)
                        : _buildTopBar(context),
                  if (_error != null)
                    Container(
                      width: double.infinity,
                      margin: EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        compact ? 4 : AppSpacing.xs,
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: compact ? 4 : AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: colors.danger.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              _error!,
                              maxLines: compact ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.latchText.bodySmall?.copyWith(
                                color: colors.danger,
                              ),
                            ),
                          ),
                          if (_activeAgentSession != null && !_attaching)
                            TextButton(
                              key: const ValueKey<String>(
                                'agent-retry-attach-button',
                              ),
                              onPressed: _retryAttachCurrentSession,
                              style: TextButton.styleFrom(
                                foregroundColor: colors.danger,
                                minimumSize: const Size(44, 32),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text('重试附着'),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: ClipRect(
                            child: _buildAssistView(
                              context,
                              showWorkProcess: showWorkProcess,
                              collapseWorkProcess: collapseWorkProcess,
                              bottomPadding: contentBottomPadding,
                            ),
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
            ),
            Positioned(
              left: sideInset,
              right: sideInset,
              bottom: bottomInset,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (_prompt != null)
                    _buildApprovalBar(context, _prompt!, compact: compact),
                  _buildInputDock(context, glassEnabled: liquidGlass),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCompactTopBar(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final active = _activeAgentSession;
    final title =
        active?.title ??
        (_loadingSessions
            ? '正在加载会话…'
            : _agentSessions.isEmpty
            ? '暂无 ${_selectedAgent.label} 会话'
            : '${_selectedAgent.label} 会话');
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 2, AppSpacing.md, 2),
      child: Row(
        children: <Widget>[
          PopupMenuButton<AgentCli>(
            key: const ValueKey<String>('agent-selector'),
            tooltip: '选择 Agent',
            elevation: 0,
            shadowColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            color: colors.floatingSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.hairline),
            ),
            onSelected: (agent) => unawaited(_selectAgent(agent)),
            itemBuilder: (context) => <PopupMenuEntry<AgentCli>>[
              for (final agent in AgentCli.values)
                PopupMenuItem<AgentCli>(
                  key: ValueKey<String>('agent-option-${agent.id}'),
                  value: agent,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        _iconForAgent(agent),
                        size: 18,
                        color: agent == _selectedAgent
                            ? colors.accent
                            : colors.textSecondary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(agent.label),
                    ],
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    _iconForAgent(_selectedAgent),
                    size: 15,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _selectedAgent.label,
                    key: const ValueKey<String>('agent-selector-label'),
                    style: text.titleMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey<String>('agent-session-title-button'),
                borderRadius: BorderRadius.circular(AppRadii.control),
                onTap: _loadingSessions ? null : _openSessionPicker,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: Text(
                    title,
                    key: const ValueKey<String>('agent-session-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey<String>('agent-refresh-sessions'),
            tooltip: '刷新会话',
            onPressed: _loadingSessions || _attaching ? null : _refreshSessions,
            style: IconButton.styleFrom(
              backgroundColor: colors.surfaceRaised,
              foregroundColor: colors.textSecondary,
              disabledBackgroundColor: colors.surfaceRaised.withValues(
                alpha: 0.5,
              ),
              minimumSize: const Size(36, 36),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 18),
          ),
        ],
      ),
    );
  }

  static IconData _iconForAgent(AgentCli agent) {
    return switch (agent) {
      AgentCli.opencode => Icons.auto_awesome_rounded,
      AgentCli.claudeCode => Icons.psychology_outlined,
      AgentCli.codex => Icons.code_rounded,
      AgentCli.antigravity => Icons.rocket_launch_outlined,
    };
  }

  Widget _buildTopBar(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final active = _activeAgentSession;
    final title =
        active?.title ??
        (_loadingSessions
            ? '正在加载会话…'
            : _agentSessions.isEmpty
            ? '暂无 ${_selectedAgent.label} 会话'
            : '${_selectedAgent.label} 会话');
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              PopupMenuButton<AgentCli>(
                key: const ValueKey<String>('agent-selector'),
                tooltip: '选择 Agent',
                elevation: 0,
                shadowColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                color: colors.floatingSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: colors.hairline),
                ),
                onSelected: (agent) => unawaited(_selectAgent(agent)),
                itemBuilder: (context) => <PopupMenuEntry<AgentCli>>[
                  for (final agent in AgentCli.values)
                    PopupMenuItem<AgentCli>(
                      key: ValueKey<String>('agent-option-${agent.id}'),
                      value: agent,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            _iconForAgent(agent),
                            size: 18,
                            color: agent == _selectedAgent
                                ? colors.accent
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            agent.label,
                            style: text.bodyMedium?.copyWith(
                              color: agent == _selectedAgent
                                  ? colors.accent
                                  : colors.textPrimary,
                              fontWeight: agent == _selectedAgent
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceRaised,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        _iconForAgent(_selectedAgent),
                        size: 16,
                        color: colors.accent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _selectedAgent.label,
                        key: const ValueKey<String>('agent-selector-label'),
                        style: text.titleMedium?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 20,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey<String>('agent-refresh-sessions'),
                tooltip: '刷新会话',
                onPressed: _loadingSessions || _attaching
                    ? null
                    : _refreshSessions,
                style: IconButton.styleFrom(
                  backgroundColor: colors.surfaceRaised,
                  foregroundColor: colors.textSecondary,
                  disabledBackgroundColor: colors.surfaceRaised.withValues(
                    alpha: 0.5,
                  ),
                  minimumSize: const Size(36, 36),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey<String>('agent-session-title-button'),
              borderRadius: BorderRadius.circular(AppRadii.control),
              onTap: _loadingSessions ? null : _openSessionPicker,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        key: const ValueKey<String>('agent-session-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: colors.textSecondary,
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

  Widget _buildAssistView(
    BuildContext context, {
    required bool showWorkProcess,
    required bool collapseWorkProcess,
    required double bottomPadding,
  }) {
    if (_activeAgentSession == null) {
      if (_loadingSessions || _attaching) {
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: const Center(child: CircularProgressIndicator()),
        );
      }
      if (_agentSessionsError != null) {
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: '加载会话失败',
            message: _agentSessionsError!,
            actionLabel: '重试',
            onAction: _bootstrap,
          ),
        );
      }
      if (_agentSessions.isEmpty) {
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: EmptyState(
            icon: Icons.smart_toy_outlined,
            title: '暂无 ${_selectedAgent.label} 会话',
            message: '请确认 VPS 已安装 ${_selectedAgent.label} 并创建过会话，然后点击右上角刷新。',
            actionLabel: '刷新',
            onAction: _bootstrap,
          ),
        );
      }
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding),
        child: const EmptyState(
          icon: Icons.forum_outlined,
          title: '请选择会话',
          message: '点击上方会话标题选择要查看的会话。',
        ),
      );
    }
    return _buildConversationView(
      context,
      showWorkProcess: showWorkProcess,
      collapseWorkProcess: collapseWorkProcess,
      bottomPadding: bottomPadding,
    );
  }

  Widget _buildConversationView(
    BuildContext context, {
    required bool showWorkProcess,
    required bool collapseWorkProcess,
    required double bottomPadding,
  }) {
    if (_loadingConversation && _conversation.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('正在加载会话消息…', style: context.latchText.bodySmall),
            ],
          ),
        ),
      );
    }
    if (_conversationError != null && _conversation.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding),
        child: EmptyState(
          icon: Icons.cloud_off_rounded,
          title: '加载对话失败',
          message: _conversationError!,
          actionLabel: '重试',
          onAction: () {
            final active = _activeAgentSession;
            if (active != null) {
              unawaited(_loadConversation(active));
            }
          },
        ),
      );
    }
    final visibleMessages = _conversation
        .where((message) {
          if (message.isUser || message.text.isNotEmpty) {
            return true;
          }
          return showWorkProcess &&
              (message.reasoning.isNotEmpty || message.toolCalls.isNotEmpty);
        })
        .toList(growable: false);
    final refreshError = _conversationError ?? _agentSessionsError;
    if (visibleMessages.isEmpty) {
      return Column(
        children: <Widget>[
          if (refreshError != null)
            _buildRefreshErrorBanner(context, refreshError),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomPadding),
              child: const EmptyState(
                icon: Icons.forum_outlined,
                title: '暂无对话消息',
                message: '在下方输入指令开始对话。',
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: <Widget>[
        if (refreshError != null)
          _buildRefreshErrorBanner(context, refreshError),
        Expanded(
          child: ListView.separated(
            key: const ValueKey<String>('agent-conversation-list'),
            controller: _conversationScrollController,
            padding: EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              bottomPadding + AppSpacing.md,
            ),
            itemCount: visibleMessages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 22),
            itemBuilder: (context, index) {
              final message = visibleMessages[index];
              return message.isUser
                  ? _UserBubble(
                      key: ValueKey<String>('agent-user-${message.id}'),
                      text: message.text,
                    )
                  : _AssistantMessageCard(
                      key: ValueKey<String>('agent-assistant-${message.id}'),
                      message: message,
                      agentLabel: _selectedAgent.label,
                      showWorkProcess: showWorkProcess,
                      collapseWorkProcess: collapseWorkProcess,
                    );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRefreshErrorBanner(BuildContext context, String message) {
    final colors = context.latchColors;
    return Container(
      key: const ValueKey<String>('agent-refresh-error'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        0,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.warning_amber_rounded, size: 16, color: colors.warning),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              '刷新失败：$message',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.latchText.bodySmall?.copyWith(
                color: colors.warning,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey<String>('agent-refresh-retry'),
            onPressed: _refreshSessions,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildApprovalBar(
    BuildContext context,
    AgentPromptView prompt, {
    bool compact = false,
  }) {
    final colors = context.latchColors;
    final text = context.latchText;
    if (compact) {
      return Container(
        key: const ValueKey<String>('agent-approval-bar'),
        margin: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.warning.withValues(alpha: colors.isDark ? 0.10 : 0.08),
            colors.floatingSurface,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppShadows.floating(context),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.verified_outlined, size: 16, color: colors.warning),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${prompt.promptType} · ${prompt.summary}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            FilledButton(
              key: const ValueKey<String>('agent-approve-button'),
              onPressed: _canSubmitInput
                  ? () => _respondPrompt('approve')
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: colors.success,
                foregroundColor: colors.background,
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('批准'),
            ),
            const SizedBox(width: 4),
            OutlinedButton(
              key: const ValueKey<String>('agent-reject-button'),
              onPressed: _canSubmitInput
                  ? () => _respondPrompt('reject')
                  : null,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('拒绝'),
            ),
            const SizedBox(width: 4),
            OutlinedButton(
              key: const ValueKey<String>('agent-terminate-button'),
              onPressed: _canSendInput
                  ? () => _respondPrompt('terminate')
                  : null,
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.danger.withValues(alpha: 0.10),
                foregroundColor: colors.danger,
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('终止'),
            ),
          ],
        ),
      );
    }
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
        color: Color.alphaBlend(
          colors.warning.withValues(alpha: colors.isDark ? 0.10 : 0.08),
          colors.floatingSurface,
        ),
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: AppShadows.floating(context),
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
                  onPressed: _canSubmitInput
                      ? () => _respondPrompt('approve')
                      : null,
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
                  onPressed: _canSubmitInput
                      ? () => _respondPrompt('reject')
                      : null,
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
                  onPressed: _canSubmitInput
                      ? () => _respondPrompt('terminate')
                      : null,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: colors.danger.withValues(alpha: 0.10),
                    foregroundColor: colors.danger,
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

  Widget _buildInputDock(BuildContext context, {required bool glassEnabled}) {
    final colors = context.latchColors;
    final text = context.latchText;
    final hasText = _inputController.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: ConsoleInputBar(
        key: const ValueKey<String>('agent-input-bar'),
        glassEnabled: glassEnabled,
        fieldKey: const ValueKey<String>('agent-input-field'),
        sendButtonKey: const ValueKey<String>('agent-send-button'),
        controller: _inputController,
        hintText: '输入指令或消息…',
        enabled: _canSendInput,
        sendEnabled: hasText && _canSubmitInput,
        minLines: 1,
        maxLines: 5,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        style: text.bodyLarge?.copyWith(
          fontSize: 15,
          color: colors.textPrimary,
          height: 1.35,
        ),
        onSend: _sendUserInput,
      ),
    );
  }

  Future<void> _sendUserInput() async {
    final attachmentId = _attachmentId;
    final text = _inputController.text;
    if (!_canSendInput ||
        _hasPendingSend ||
        attachmentId == null ||
        text.trim().isEmpty) {
      return;
    }
    final generation = _selectionGeneration;
    final gateway = ref.read(hostConsoleGatewayProvider);
    setState(() => _sendInFlightAttachmentId = attachmentId);
    try {
      await gateway.sendAgentInput(
        widget.host.id,
        attachmentId,
        utf8.encode(text),
        useBracketedPaste: true,
      );
      if (!mounted ||
          generation != _selectionGeneration ||
          _attachmentId != attachmentId) {
        return;
      }
      final current = _inputController.text;
      if (current == text) {
        _inputController.clear();
      } else if (current.startsWith(text)) {
        final remaining = current.substring(text.length);
        _inputController.value = TextEditingValue(
          text: remaining,
          selection: TextSelection.collapsed(offset: remaining.length),
        );
      }
      if (_activeAgentSession != null) {
        _scheduleConversationRefresh(delay: const Duration(milliseconds: 600));
      }
    } catch (error) {
      if (mounted &&
          generation == _selectionGeneration &&
          _attachmentId == attachmentId) {
        _showError('发送失败：$error');
      }
    } finally {
      if (mounted && _sendInFlightAttachmentId == attachmentId) {
        setState(() => _sendInFlightAttachmentId = null);
      }
    }
  }

  Future<void> _respondPrompt(String action) async {
    final attachmentId = _attachmentId;
    if (!_canSendInput || _hasPendingSend || attachmentId == null) {
      return;
    }
    final generation = _selectionGeneration;
    final prompt = _prompt;
    final gateway = ref.read(hostConsoleGatewayProvider);
    final bytes = agentPromptResponseBytes(
      action,
      promptType: prompt?.promptType,
      summary: prompt?.summary,
    );
    setState(() => _sendInFlightAttachmentId = attachmentId);
    try {
      await gateway.sendAgentInput(
        widget.host.id,
        attachmentId,
        bytes,
        useBracketedPaste: false,
      );
      if (mounted &&
          generation == _selectionGeneration &&
          _attachmentId == attachmentId) {
        setState(() => _prompt = null);
      }
    } catch (error) {
      if (mounted &&
          generation == _selectionGeneration &&
          _attachmentId == attachmentId) {
        _showError('审批发送失败：$error');
      }
    } finally {
      if (mounted && _sendInFlightAttachmentId == attachmentId) {
        setState(() => _sendInFlightAttachmentId = null);
      }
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

List<int> agentPromptResponseBytes(
  String action, {
  String? promptType,
  String? summary,
}) {
  if (action != 'approve' && action != 'reject') {
    return const <int>[0x03];
  }
  final lowerSummary = (summary ?? '').toLowerCase();
  final hasNumberedMenu =
      RegExp(r'(?:^|\s|❯|>)1\.').hasMatch(lowerSummary) &&
      RegExp(r'(?:^|\s|❯|>)2\.').hasMatch(lowerSummary);
  if (promptType == 'selection' ||
      (promptType == 'permission_confirm' && hasNumberedMenu)) {
    return utf8.encode(action == 'approve' ? '1\r' : '2\r');
  }
  final isEnterConfirm =
      lowerSummary.contains('press enter') || lowerSummary.contains('[enter]');
  if (promptType == 'confirm' && isEnterConfirm) {
    return action == 'approve' ? utf8.encode('\r') : const <int>[0x1b];
  }
  return utf8.encode(action == 'approve' ? 'y\r' : 'n\r');
}

class _AgentSessionSheet extends StatefulWidget {
  const _AgentSessionSheet({required this.sessions, required this.agentLabel});

  final List<AgentSessionView> sessions;
  final String agentLabel;

  @override
  State<_AgentSessionSheet> createState() => _AgentSessionSheetState();
}

class _AgentSessionSheetState extends State<_AgentSessionSheet> {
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
        '未检测到 ${widget.agentLabel} 会话。\n请确认 VPS 已安装对应 CLI 并创建过会话，然后返回点击右上角刷新。',
        key: const ValueKey<String>('agent-sessions-empty'),
        style: text.bodyMedium?.copyWith(color: colors.textSecondary),
      );
    }
    final sessions = _filtered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const ValueKey<String>('agent-session-search'),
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
                  Divider(height: 1, color: colors.hairline),
              itemBuilder: (context, index) {
                final session = sessions[index];
                final updated = _formatUpdatedAt(session.updatedAtMs);
                return Material(
                  color: Colors.transparent,
                  child: ListTile(
                    key: ValueKey<String>('agent-session-${session.id}'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xxs,
                      vertical: AppSpacing.xxs,
                    ),
                    title: Text(
                      session.title.isEmpty ? session.id : session.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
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
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: colors.textMuted,
                    ),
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

class _AssistantMessageCard extends StatefulWidget {
  const _AssistantMessageCard({
    super.key,
    required this.message,
    required this.agentLabel,
    required this.showWorkProcess,
    required this.collapseWorkProcess,
  });

  final AgentConversationMessageView message;
  final String agentLabel;
  final bool showWorkProcess;
  final bool collapseWorkProcess;

  @override
  State<_AssistantMessageCard> createState() => _AssistantMessageCardState();
}

class _AssistantMessageCardState extends State<_AssistantMessageCard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.collapseWorkProcess;
  }

  @override
  void didUpdateWidget(covariant _AssistantMessageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapseWorkProcess != widget.collapseWorkProcess) {
      _expanded = !widget.collapseWorkProcess;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final textTheme = context.latchText;
    final message = widget.message;
    final hasWork =
        message.reasoning.isNotEmpty || message.toolCalls.isNotEmpty;
    final showWork = widget.showWorkProcess && hasWork;
    final hasText = message.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          widget.agentLabel,
          style: textTheme.titleMedium?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        if (showWork) ...<Widget>[
          _WorkProcessSection(
            message: message,
            expanded: _expanded,
            onToggle: () => setState(() => _expanded = !_expanded),
          ),
          if (hasText) const SizedBox(height: AppSpacing.sm),
        ],
        if (hasText)
          _ChatMarkdown(
            key: ValueKey<String>('agent-markdown-${message.id}'),
            text: message.text,
          ),
      ],
    );
  }
}

class _WorkProcessSection extends StatelessWidget {
  const _WorkProcessSection({
    required this.message,
    required this.expanded,
    required this.onToggle,
  });

  final AgentConversationMessageView message;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final running = message.toolCalls.any(
      (tool) => _toolStatusVisual(tool.status, colors).$2 == '运行中',
    );
    final toolCount = message.toolCalls.length;
    final workItems = message.orderedWorkItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey<String>('agent-work-toggle-${message.id}'),
            borderRadius: BorderRadius.circular(AppRadii.control),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.account_tree_outlined,
                    size: 15,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '工作过程',
                    style: text.bodySmall?.copyWith(
                      color: colors.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (toolCount > 0) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      '$toolCount 个工具${running ? ' · 运行中' : ''}',
                      style: AppTextStyles.mono(
                        size: 10.5,
                        color: running ? colors.warning : colors.textMuted,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded) ...<Widget>[
          const SizedBox(height: AppSpacing.xxs),
          Container(
            key: ValueKey<String>('agent-work-list-${message.id}'),
            width: double.infinity,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: colors.surfaceInset,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _buildWorkTiles(message.id, workItems),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildWorkTiles(
    String messageId,
    List<AgentWorkItemView> items,
  ) {
    final tiles = <Widget>[];
    var thoughtIndex = 0;
    var toolIndex = 0;
    for (final item in items) {
      if (item.kind == AgentWorkItemKind.thought) {
        final index = thoughtIndex++;
        tiles.add(
          _ThinkingTile(
            key: ValueKey<String>('agent-work-thought-$messageId-$index'),
            text: item.text,
            detailKey: ValueKey<String>(
              'agent-work-thought-detail-$messageId-$index',
            ),
          ),
        );
      } else {
        final tool = item.toolCall;
        if (tool == null) {
          continue;
        }
        final index = toolIndex++;
        tiles.add(
          _ToolCallTile(
            key: ValueKey<String>('agent-work-tool-$messageId-$index'),
            tool: tool,
            detailKey: ValueKey<String>(
              'agent-work-tool-detail-$messageId-$index',
            ),
          ),
        );
      }
    }
    return tiles;
  }
}

String _reasoningPreview(String raw) {
  var value = raw
      .replaceAll(RegExp(r'```[\s\S]*?```'), '代码片段')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1] ?? '')
      .replaceAll(RegExp(r'`'), '')
      .replaceAll(RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '')
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (value.isEmpty) {
    return '查看思考内容';
  }
  if (value.length > 80) {
    value = '${value.substring(0, 80)}…';
  }
  return value;
}

class _WorkItemIcon extends StatelessWidget {
  const _WorkItemIcon({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 22,
      child: Icon(icon, size: 17, color: color),
    );
  }
}

class _ThinkingTile extends StatefulWidget {
  const _ThinkingTile({super.key, required this.text, required this.detailKey});

  final String text;
  final Key detailKey;

  @override
  State<_ThinkingTile> createState() => _ThinkingTileState();
}

class _ThinkingTileState extends State<_ThinkingTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final preview = _reasoningPreview(widget.text);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _WorkItemIcon(
                    icon: Icons.psychology_outlined,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Text(
                          '思考',
                          style: text.bodySmall?.copyWith(
                            color: colors.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!_expanded && preview.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: colors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
              if (_expanded)
                Padding(
                  padding: const EdgeInsets.only(left: 32, top: 8, right: 4),
                  child: Container(
                    key: widget.detailKey,
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    decoration: BoxDecoration(
                      color: colors.surface.withValues(
                        alpha: colors.isDark ? 0.55 : 0.72,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _ChatMarkdown(text: widget.text),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _toolIcon(String name) {
  final normalized = name.toLowerCase();
  if (normalized.contains('shell') ||
      normalized.contains('bash') ||
      normalized.contains('exec') ||
      normalized.contains('command') ||
      normalized.contains('terminal')) {
    return Icons.terminal_rounded;
  }
  if (normalized.contains('write') ||
      normalized.contains('edit') ||
      normalized.contains('patch') ||
      normalized.contains('replace')) {
    return Icons.edit_note_rounded;
  }
  if (normalized.contains('read') || normalized.contains('file')) {
    return Icons.description_outlined;
  }
  if (normalized.contains('search') ||
      normalized.contains('grep') ||
      normalized.contains('glob') ||
      normalized.contains('find')) {
    return Icons.search_rounded;
  }
  if (normalized.contains('web') ||
      normalized.contains('fetch') ||
      normalized.contains('browser') ||
      normalized.contains('http')) {
    return Icons.language_rounded;
  }
  return Icons.build_circle_outlined;
}

(Color, String) _toolStatusVisual(String status, LatchColors colors) {
  final normalized = status.toLowerCase();
  return switch (normalized) {
    'completed' ||
    'success' ||
    'done' ||
    'succeeded' => (colors.success, '已完成'),
    'running' ||
    'pending' ||
    'in_progress' ||
    'queued' => (colors.warning, '运行中'),
    'error' || 'failed' || 'cancelled' => (colors.danger, '失败'),
    _ => (colors.textMuted, status.isEmpty ? '未知' : status),
  };
}

class _ToolCallTile extends StatefulWidget {
  const _ToolCallTile({super.key, required this.tool, required this.detailKey});

  final AgentToolCallView tool;
  final Key detailKey;

  @override
  State<_ToolCallTile> createState() => _ToolCallTileState();
}

class _ToolCallTileState extends State<_ToolCallTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final (color, label) = _toolStatusVisual(widget.tool.status, colors);
    final detail = widget.tool.detail.trim();
    final hasDetail = detail.isNotEmpty;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: hasDetail ? () => setState(() => _expanded = !_expanded) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _WorkItemIcon(
                    icon: _toolIcon(widget.tool.name),
                    color: color,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${widget.tool.name} · $label',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.mono(
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (!_expanded && hasDetail) ...<Widget>[
                          const SizedBox(height: 3),
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.mono(
                              size: 10.5,
                              color: colors.textMuted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasDetail) ...<Widget>[
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
              if (_expanded)
                Padding(
                  padding: const EdgeInsets.only(left: 32, top: 8, right: 4),
                  child: Container(
                    key: widget.detailKey,
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.codeBackground,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      detail,
                      style: AppTextStyles.mono(
                        size: 11.5,
                        color: colors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatMarkdown extends StatelessWidget {
  const _ChatMarkdown({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final textTheme = context.latchText;
    final baseStyle =
        textTheme.bodyLarge?.copyWith(
          color: Color.lerp(colors.textPrimary, colors.textSecondary, 0.45),
          height: 1.65,
        ) ??
        const TextStyle(height: 1.65);
    final tableStyle =
        textTheme.bodyMedium?.copyWith(
          color: colors.textPrimary,
          height: 1.45,
        ) ??
        baseStyle;
    final blocks = <Widget>[];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final paragraph = <String>[];

    void flushParagraph() {
      if (paragraph.isEmpty) {
        return;
      }
      blocks.add(_ChatInlineText(text: paragraph.join('\n'), style: baseStyle));
      paragraph.clear();
    }

    var index = 0;
    while (index < lines.length) {
      final line = lines[index];
      final trimmedRight = line.trimRight();
      final trimmed = trimmedRight.trimLeft();
      final fence = RegExp(r'^(`{3,}|~{3,})\s*([^\s`]*).*$')
          .firstMatch(trimmed);
      if (fence != null) {
        flushParagraph();
        final marker = fence.group(1)!;
        final language = (fence.group(2) ?? '').trim();
        final code = <String>[];
        index++;
        while (index < lines.length) {
          final candidate = lines[index].trimLeft();
          if (candidate.startsWith(marker) &&
              candidate.replaceAll(RegExp(r'[`~]'), '').trim().isEmpty) {
            index++;
            break;
          }
          code.add(lines[index]);
          index++;
        }
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _CodeBlock(code: code.join('\n'), language: language),
          ),
        );
        continue;
      }
      final table = _parseChatTable(lines, index);
      if (table != null) {
        flushParagraph();
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _ChatTable(table: table, style: tableStyle),
          ),
        );
        index = table.nextIndex;
        continue;
      }
      if (trimmed.isEmpty) {
        flushParagraph();
        if (blocks.isNotEmpty) {
          blocks.add(const SizedBox(height: 6));
        }
        index++;
        continue;
      }
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const Divider(height: 16));
        index++;
        continue;
      }
      final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
      if (heading != null) {
        flushParagraph();
        final level = heading.group(1)!.length;
        final style =
            (level <= 2 ? textTheme.titleMedium : textTheme.bodyLarge)
                ?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                  height: 1.35,
                ) ??
            baseStyle;
        blocks.add(
          Padding(
            padding: EdgeInsets.only(top: blocks.isEmpty ? 0 : 4, bottom: 2),
            child: _ChatInlineText(text: heading.group(2)!, style: style),
          ),
        );
        index++;
        continue;
      }
      final task = RegExp(r'^(\s*)[-*+]\s+\[([ xX])\]\s+(.*)$')
          .firstMatch(trimmedRight);
      if (task != null) {
        flushParagraph();
        final indent = task.group(1)!.length;
        final checked = task.group(2)!.toLowerCase() == 'x';
        blocks.add(
          Padding(
            padding: EdgeInsets.only(left: indent * 4.0 + 2, top: 1, bottom: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Icon(
                    checked
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 16,
                    color: checked ? colors.accent : colors.textMuted,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _ChatInlineText(
                    text: task.group(3)!,
                    style: baseStyle,
                  ),
                ),
              ],
            ),
          ),
        );
        index++;
        continue;
      }
      final bullet = RegExp(r'^(\s*)[-*+]\s+(.*)$').firstMatch(trimmedRight);
      if (bullet != null) {
        flushParagraph();
        final indent = bullet.group(1)!.length;
        blocks.add(
          Padding(
            padding: EdgeInsets.only(left: indent * 4.0 + 2, top: 1, bottom: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '•',
                  style: baseStyle.copyWith(
                    color: colors.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _ChatInlineText(
                    text: bullet.group(2)!,
                    style: baseStyle,
                  ),
                ),
              ],
            ),
          ),
        );
        index++;
        continue;
      }
      final numbered = RegExp(r'^(\s*)(\d+)\.\s+(.*)$')
          .firstMatch(trimmedRight);
      if (numbered != null) {
        flushParagraph();
        final indent = numbered.group(1)!.length;
        blocks.add(
          Padding(
            padding: EdgeInsets.only(left: indent * 4.0 + 2, top: 1, bottom: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 22,
                  child: Text(
                    '${numbered.group(2)}.',
                    style: baseStyle.copyWith(
                      color: colors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _ChatInlineText(
                    text: numbered.group(3)!,
                    style: baseStyle,
                  ),
                ),
              ],
            ),
          ),
        );
        index++;
        continue;
      }
      final quote = RegExp(r'^>\s?(.*)$').firstMatch(trimmed);
      if (quote != null) {
        flushParagraph();
        blocks.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: colors.accent.withValues(alpha: 0.5),
                  width: 3,
                ),
              ),
            ),
            child: _ChatInlineText(
              text: quote.group(1)!,
              style: baseStyle.copyWith(color: colors.textSecondary),
            ),
          ),
        );
        index++;
        continue;
      }
      paragraph.add(trimmedRight);
      index++;
    }
    flushParagraph();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }
}

class _ChatTableData {
  const _ChatTableData({
    required this.headers,
    required this.alignments,
    required this.rows,
    required this.nextIndex,
  });

  final List<String> headers;
  final List<TextAlign> alignments;
  final List<List<String>> rows;
  final int nextIndex;
}

List<String> _splitTableRow(String line) {
  var trimmed = line.trim();
  if (trimmed.startsWith('|')) {
    trimmed = trimmed.substring(1);
  }
  if (trimmed.endsWith('|') && !trimmed.endsWith(r'\|')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  final cells = <String>[];
  final buffer = StringBuffer();
  for (var i = 0; i < trimmed.length; i++) {
    final char = trimmed[i];
    if (char == r'\' && i + 1 < trimmed.length && trimmed[i + 1] == '|') {
      buffer.write('|');
      i++;
      continue;
    }
    if (char == '|') {
      cells.add(buffer.toString().trim());
      buffer.clear();
      continue;
    }
    buffer.write(char);
  }
  cells.add(buffer.toString().trim());
  return cells;
}

bool _isTableSeparator(String line, int columns) {
  if (!line.contains('|')) {
    return false;
  }
  final cells = _splitTableRow(line);
  if (cells.length != columns) {
    return false;
  }
  final pattern = RegExp(r'^:?-{3,}:?$');
  return cells.every(pattern.hasMatch);
}

_ChatTableData? _parseChatTable(List<String> lines, int index) {
  if (index + 1 >= lines.length) {
    return null;
  }
  final headerLine = lines[index];
  if (!headerLine.contains('|')) {
    return null;
  }
  final headers = _splitTableRow(headerLine);
  if (headers.length < 2) {
    return null;
  }
  final separatorLine = lines[index + 1];
  if (!_isTableSeparator(separatorLine, headers.length)) {
    return null;
  }
  final alignments = _splitTableRow(separatorLine)
      .map((cell) {
        final left = cell.startsWith(':');
        final right = cell.endsWith(':');
        if (left && right) {
          return TextAlign.center;
        }
        if (right) {
          return TextAlign.right;
        }
        return TextAlign.left;
      })
      .toList(growable: false);
  final rows = <List<String>>[];
  var next = index + 2;
  while (next < lines.length) {
    final line = lines[next];
    if (line.trim().isEmpty || !line.contains('|')) {
      break;
    }
    if (_isTableSeparator(line, headers.length)) {
      next++;
      continue;
    }
    final cells = _splitTableRow(line);
    rows.add(
      List<String>.generate(
        headers.length,
        (column) => column < cells.length ? cells[column] : '',
      ),
    );
    next++;
  }
  return _ChatTableData(
    headers: headers,
    alignments: alignments,
    rows: rows,
    nextIndex: next,
  );
}

class _ChatTable extends StatelessWidget {
  const _ChatTable({required this.table, required this.style});

  final _ChatTableData table;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final headerStyle = style.copyWith(
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    final bodyStyle = style.copyWith(color: colors.textSecondary);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceInset.withValues(
          alpha: colors.isDark ? 0.55 : 0.6,
        ),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: <TableRow>[
                  TableRow(
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(
                        alpha: colors.isDark ? 0.10 : 0.07,
                      ),
                    ),
                    children: <Widget>[
                      for (
                        var column = 0;
                        column < table.headers.length;
                        column++
                      )
                        _buildCell(
                          table.headers[column],
                          headerStyle,
                          table.alignments[column],
                        ),
                    ],
                  ),
                  for (final row in table.rows)
                    TableRow(
                      children: <Widget>[
                        for (
                          var column = 0;
                          column < table.headers.length;
                          column++
                        )
                          _buildCell(
                            column < row.length ? row[column] : '',
                            bodyStyle,
                            table.alignments[column],
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCell(String text, TextStyle style, TextAlign align) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: _ChatInlineText(text: text, style: style, textAlign: align),
      ),
    );
  }
}

class _ChatInlineText extends StatelessWidget {
  const _ChatInlineText({
    required this.text,
    required this.style,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return SelectableText.rich(
      TextSpan(style: style, children: _parseInlineSpans(text, style, colors)),
      textAlign: textAlign,
    );
  }
}

List<InlineSpan> _parseInlineSpans(
  String text,
  TextStyle base,
  LatchColors colors,
) {
  final pattern = RegExp(
    r'`([^`]+)`'
    r'|\*\*([^*\n]+)\*\*'
    r'|__([^_\n]+)__'
    r'|~~([^~\n]+)~~'
    r'|\*([^*\n]+)\*'
    r'|_([^_\n]+)_'
    r'|\[([^\]]+)\]\(([^)\s]+)(?:\s+"[^"]*")?\)',
  );
  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }
    if (match.group(1) != null) {
      final isDark = colors.surface.computeLuminance() < 0.5;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 1),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              match.group(1)!,
              style: AppTextStyles.mono(
                size: 12,
                weight: FontWeight.w600,
                color: colors.accent,
              ),
            ),
          ),
        ),
      );
    } else if (match.group(2) != null || match.group(3) != null) {
      spans.add(
        TextSpan(
          text: match.group(2) ?? match.group(3),
          style: base.copyWith(
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
        ),
      );
    } else if (match.group(4) != null) {
      spans.add(
        TextSpan(
          text: match.group(4),
          style: base.copyWith(
            decoration: TextDecoration.lineThrough,
            color: colors.textMuted,
          ),
        ),
      );
    } else if (match.group(5) != null || match.group(6) != null) {
      spans.add(
        TextSpan(
          text: match.group(5) ?? match.group(6),
          style: base.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    } else if (match.group(7) != null) {
      spans.add(
        TextSpan(
          text: match.group(7),
          style: base.copyWith(
            color: colors.accent,
            decoration: TextDecoration.underline,
          ),
        ),
      );
    }
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }
  return spans;
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.code, this.language = ''});

  final String code;
  final String language;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.codeBackground,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (language.isNotEmpty) ...<Widget>[
            Text(
              language,
              style: AppTextStyles.mono(
                size: 10.5,
                weight: FontWeight.w600,
                color: colors.accent,
              ),
            ),
            const SizedBox(height: 6),
          ],
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              code,
              style: AppTextStyles.mono(
                size: 11.5,
                color: colors.textSecondary,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({super.key, required this.text});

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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colors.isDark
                ? Color.alphaBlend(
                    colors.accent.withValues(alpha: .18),
                    colors.accentSoft,
                  )
                : colors.accentSoft,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: SelectableText(
            text,
            style: textTheme.bodyLarge?.copyWith(
              color: colors.textPrimary,
              height: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

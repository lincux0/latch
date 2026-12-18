import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/app_platform_policy.dart';
import '../../../core/security/credential_vault.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../models/host_profile.dart';

class HostFormSubmission {
  const HostFormSubmission({required this.profile, this.credential});

  final HostProfile profile;
  final HostCredential? credential;
}

Future<HostFormSubmission?> showHostFormSheet(
  BuildContext context, {
  HostProfile? host,
}) {
  return AppBottomSheet.show<HostFormSubmission>(
    context: context,
    title: host == null ? '添加主机' : '编辑主机',
    subtitle: '配置 SSH 连接与安全凭证',
    child: HostFormSheet(initialHost: host),
  );
}

class HostFormSheet extends StatefulWidget {
  const HostFormSheet({super.key, this.initialHost});

  final HostProfile? initialHost;

  @override
  State<HostFormSheet> createState() => _HostFormSheetState();
}

class _HostFormSheetState extends State<HostFormSheet> {
  AppPlatformPolicy _platformPolicy(BuildContext context) {
    try {
      return ProviderScope.containerOf(
        context,
        listen: false,
      ).read(appPlatformPolicyProvider);
    } catch (_) {
      return const AppPlatformPolicy();
    }
  }
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  late final TextEditingController _osTagController;
  final TextEditingController _secretController = TextEditingController();
  final TextEditingController _passphraseController = TextEditingController();
  HostAuthMethod _authMethod = HostAuthMethod.password;
  AutovalidateMode _autovalidateMode = AutovalidateMode.disabled;

  bool get _isEditing => widget.initialHost != null;

  @override
  void initState() {
    super.initState();
    unawaited(_setSecureScreen(true));
    final host = widget.initialHost;
    _nameController = TextEditingController(text: host?.name ?? '');
    _hostController = TextEditingController(text: host?.host ?? '');
    _portController = TextEditingController(text: '${host?.port ?? 22}');
    _usernameController = TextEditingController(text: host?.username ?? 'root');
    _osTagController = TextEditingController(text: host?.osTag ?? 'Linux');
  }

  @override
  void dispose() {
    unawaited(_setSecureScreen(false));
    _nameController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _osTagController.dispose();
    _secretController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _setSecureScreen(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await const MethodChannel(
        'com.latch.latch/screen_security',
      ).invokeMethod<void>('setSecure', enabled);
    } on MissingPluginException {
      // Tests and non-Android hosts do not register the platform channel.
    } on PlatformException {
      // Keep credential entry usable even if the host window rejects flag updates.
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      if (_autovalidateMode != AutovalidateMode.onUserInteraction) {
        setState(() => _autovalidateMode = AutovalidateMode.onUserInteraction);
      }
      return;
    }
    final existing = widget.initialHost;
    final host = _hostController.text.trim();
    final port = int.parse(_portController.text.trim());
    final endpointChanged =
        existing != null && (existing.host != host || existing.port != port);
    final profile = HostProfile(
      id: existing?.id ?? 'host-${DateTime.now().microsecondsSinceEpoch}',
      name: _nameController.text.trim(),
      host: host,
      port: port,
      username: _usernameController.text.trim(),
      osTag: _osTagController.text.trim().isEmpty
          ? 'Linux'
          : _osTagController.text.trim(),
      knownFingerprint: endpointChanged ? null : existing?.knownFingerprint,
      credentialRef: existing?.credentialRef,
    );
    final secret = _secretController.text;
    HostCredential? credential;
    if (secret.isNotEmpty) {
      credential = HostCredential(
        authMethod: _authMethod,
        secret: secret,
        passphrase:
            _authMethod == HostAuthMethod.privateKey &&
                _passphraseController.text.isNotEmpty
            ? _passphraseController.text
            : null,
      );
    }
    Navigator.of(context)
        .pop(HostFormSubmission(profile: profile, credential: credential));
  }

  @override
  Widget build(BuildContext context) {
    final text = context.latchText;
    final policy = _platformPolicy(context);
    final isPrivateKey = _authMethod == HostAuthMethod.privateKey;
    return Form(
      key: _formKey,
      autovalidateMode: _autovalidateMode,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextFormField(
            key: const ValueKey<String>('host-name-field'),
            controller: _nameController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '主机名称',
              hintText: '例如 生产环境 · 东京',
            ),
            validator: (value) =>
                (value == null || value.trim().isEmpty) ? '请输入主机名称' : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 3,
                child: TextFormField(
                  key: const ValueKey<String>('host-address-field'),
                  controller: _hostController,
                  textInputAction: TextInputAction.next,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '地址',
                    hintText: '203.0.113.10 或 vps.example.com',
                  ),
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? '请输入主机地址'
                      : null,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: TextFormField(
                  key: const ValueKey<String>('host-port-field'),
                  controller: _portController,
                  textInputAction: TextInputAction.next,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '端口'),
                  validator: (value) {
                    final port = int.tryParse(value?.trim() ?? '');
                    if (port == null || port < 1 || port > 65535) {
                      return '1–65535';
                    }
                    return null;
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: TextFormField(
                  key: const ValueKey<String>('host-username-field'),
                  controller: _usernameController,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '用户名'),
                  validator: (value) =>
                      (value == null || value.trim().isEmpty) ? '请输入用户名' : null,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextFormField(
                  key: const ValueKey<String>('host-os-tag-field'),
                  controller: _osTagController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '系统标签',
                    hintText: 'Ubuntu 24.04',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '认证方式',
            style: text.bodySmall?.copyWith(
              color: context.latchColors.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('auth-password-chip'),
                avatar: !isPrivateKey
                    ? null
                    : Icon(
                        Icons.password_rounded,
                        size: 18,
                        color: context.latchColors.accent,
                      ),
                label: const Text('密码'),
                selected: !isPrivateKey,
                onSelected: (_) =>
                    setState(() => _authMethod = HostAuthMethod.password),
              ),
              ChoiceChip(
                key: const ValueKey<String>('auth-key-chip'),
                avatar: isPrivateKey
                    ? null
                    : Icon(
                        Icons.key_rounded,
                        size: 18,
                        color: context.latchColors.accent,
                      ),
                label: const Text('私钥'),
                selected: isPrivateKey,
                onSelected: (_) =>
                    setState(() => _authMethod = HostAuthMethod.privateKey),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            key: const ValueKey<String>('host-secret-field'),
            controller: _secretController,
            obscureText: !isPrivateKey,
            minLines: isPrivateKey ? 4 : 1,
            maxLines: isPrivateKey ? 8 : 1,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: isPrivateKey ? '私钥 PEM' : '密码',
              hintText: _isEditing ? '留空以保留已保存的凭证' : null,
            ),
            validator: (value) {
              if (!_isEditing && (value == null || value.isEmpty)) {
                return isPrivateKey ? '请粘贴私钥内容' : '请输入密码';
              }
              return null;
            },
          ),
          if (isPrivateKey) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const ValueKey<String>('host-passphrase-field'),
              controller: _passphraseController,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '私钥口令（可选）',
                hintText: '仅加密私钥需要填写',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: context.latchColors.surfaceRaised,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: context.latchColors.accent,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    policy.credentialStorageHint,
                    style: text.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            key: const ValueKey<String>('save-host-button'),
            onPressed: _submit,
            child: Text(_isEditing ? '保存修改' : '添加主机'),
          ),
        ],
      ),
    );
  }
}

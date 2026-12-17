import 'dart:async';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/flutter_token_store.dart';
import '../utils/platform_io/platform_io.dart';
import 'stepped_thinking_indicator.dart';

enum _SsoDialogPhase { starting, pending, complete, error }

/// Interactive SSO sign-in dialog supporting RFC 8628 device-code flow
/// (all platforms) and PKCE loopback [AuthorizationCodeFlow] (desktop only).
///
/// Uses low-GPU [SteppedThinkingSpinner] indicators instead of 60 FPS spinners.
class SsoLoginDialog extends StatefulWidget {
  final OAuthProviderConfig providerConfig;
  final AuthMethod authMethod;
  final OAuthService? oauthService;
  final Future<bool> Function(Uri uri)? onLaunchUrl;
  final Duration pollTimeout;

  /// Optional test override controlling desktop loopback availability.
  final bool? forceDesktopLoopbackSupport;

  const SsoLoginDialog({
    super.key,
    required this.providerConfig,
    this.authMethod = AuthMethod.oauthDeviceCode,
    this.oauthService,
    this.onLaunchUrl,
    this.pollTimeout = const Duration(minutes: 10),
    this.forceDesktopLoopbackSupport,
  });

  /// True only on native desktop platforms where [AuthorizationCodeFlow]
  /// localhost loopback servers are supported (mobile & web fall back to
  /// device-code flow).
  static bool get supportsDesktopLoopback =>
      !kIsWeb && !isMobilePlatform && AuthorizationCodeFlow.isSupported;

  /// Opens [SsoLoginDialog] and resolves with [StoredTokens] if sign-in
  /// completed, or `null` if cancelled/closed.
  static Future<StoredTokens?> show(
    BuildContext context, {
    required OAuthProviderConfig providerConfig,
    AuthMethod authMethod = AuthMethod.oauthDeviceCode,
    OAuthService? oauthService,
    Future<bool> Function(Uri uri)? onLaunchUrl,
    Duration pollTimeout = const Duration(minutes: 10),
    bool? forceDesktopLoopbackSupport,
  }) {
    return showDialog<StoredTokens>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SsoLoginDialog(
        providerConfig: providerConfig,
        authMethod: authMethod,
        oauthService: oauthService,
        onLaunchUrl: onLaunchUrl,
        pollTimeout: pollTimeout,
        forceDesktopLoopbackSupport: forceDesktopLoopbackSupport,
      ),
    );
  }

  @override
  State<SsoLoginDialog> createState() => _SsoLoginDialogState();
}

class _SsoLoginDialogState extends State<SsoLoginDialog> {
  _SsoDialogPhase _phase = _SsoDialogPhase.starting;
  DeviceCodeResult? _deviceCode;
  Uri? _loopbackAuthorizeUri;
  bool _fellBackFromLoopback = false;
  String _statusText = 'Initializing SSO authentication...';
  String? _errorMessage;
  StoredTokens? _tokens;
  bool _copiedCode = false;
  Timer? _copiedResetTimer;
  int _flowGeneration = 0;

  OAuthService get _service =>
      widget.oauthService ?? FlutterAuthRegistry.oauthService;

  bool get _effectiveDesktopLoopback =>
      widget.forceDesktopLoopbackSupport ??
      SsoLoginDialog.supportsDesktopLoopback;

  @override
  void initState() {
    super.initState();
    _startFlow();
  }

  @override
  void dispose() {
    _flowGeneration++;
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _openBrowser(Uri uri) async {
    try {
      if (widget.onLaunchUrl != null) {
        await widget.onLaunchUrl!(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  Future<void> _startFlow() async {
    final generation = ++_flowGeneration;
    if (!mounted) return;
    setState(() {
      _phase = _SsoDialogPhase.starting;
      _deviceCode = null;
      _loopbackAuthorizeUri = null;
      _fellBackFromLoopback = false;
      _statusText =
          'Starting sign-in with ${widget.providerConfig.displayName}...';
      _errorMessage = null;
      _tokens = null;
      _copiedCode = false;
    });

    final useLoopback =
        widget.authMethod == AuthMethod.oauthAuthorizationCode &&
        widget.providerConfig.supportsAuthorizationCode &&
        _effectiveDesktopLoopback;

    final fallbackFromLoopback =
        widget.authMethod == AuthMethod.oauthAuthorizationCode && !useLoopback;

    try {
      if (useLoopback) {
        final tokens = await AuthorizationCodeFlow().authenticate(
          widget.providerConfig,
          oauthService: _service,
          timeout: widget.pollTimeout,
          onOpenBrowser: (uri) async {
            if (!mounted || generation != _flowGeneration) return;
            setState(() {
              _phase = _SsoDialogPhase.pending;
              _loopbackAuthorizeUri = uri;
              _statusText = 'Waiting for browser sign-in...';
            });
            await _openBrowser(uri);
          },
        );
        if (!mounted || generation != _flowGeneration) return;
        setState(() {
          _tokens = tokens;
          _phase = _SsoDialogPhase.complete;
        });
        return;
      }

      if (!widget.providerConfig.supportsDeviceCode) {
        throw OAuthException(
          'Provider "${widget.providerConfig.displayName}" does not have a device-code endpoint configured.',
          errorCode: 'unsupported',
        );
      }

      final device = await _service.startDeviceCode(widget.providerConfig);
      if (!mounted || generation != _flowGeneration) return;
      setState(() {
        _deviceCode = device;
        _fellBackFromLoopback = fallbackFromLoopback;
        _phase = _SsoDialogPhase.pending;
        _statusText = 'Waiting for authorization...';
      });

      final tokens = await _service.pollForToken(
        widget.providerConfig,
        device,
        timeout: widget.pollTimeout,
        onStatus: (status) {
          if (!mounted || generation != _flowGeneration) return;
          setState(() {
            _statusText = switch (status) {
              'slow_down' => 'Slowing down polling interval...',
              'authorization_pending' => 'Waiting for authorization...',
              _ => status,
            };
          });
        },
      );
      if (!mounted || generation != _flowGeneration) return;
      setState(() {
        _tokens = tokens;
        _phase = _SsoDialogPhase.complete;
      });
    } catch (e) {
      if (!mounted || generation != _flowGeneration) return;
      setState(() {
        _errorMessage = e.toString();
        _phase = _SsoDialogPhase.error;
      });
    }
  }

  Future<void> _copyUserCode(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
    } catch (_) {}
    if (!mounted) return;
    _copiedResetTimer?.cancel();
    setState(() => _copiedCode = true);
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedCode = false);
    });
  }

  String _formatExpiry(int? expiresAt) {
    if (expiresAt == null) return 'Active session stored';
    final dt = DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000).toLocal();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'Expires at $hh:$mm (${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')})';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verificationTarget =
        _deviceCode?.verificationUrlComplete ??
        _deviceCode?.verificationUrl ??
        _loopbackAuthorizeUri?.toString();

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.verified_user_outlined,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'SSO Sign In — ${widget.providerConfig.displayName}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_phase == _SsoDialogPhase.starting) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const SteppedThinkingSpinner(size: 18),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_statusText)),
                ],
              ),
            ] else if (_phase == _SsoDialogPhase.pending) ...[
              if (_fellBackFromLoopback) ...[
                Text(
                  'Using device-code login on this platform.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (_deviceCode?.userCode != null &&
                  _deviceCode!.userCode!.isNotEmpty) ...[
                Text(
                  'Enter this one-time code in your browser:',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          _deviceCode!.userCode!,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2.0,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _copyUserCode(_deviceCode!.userCode!),
                        icon: Icon(
                          _copiedCode ? Icons.check : Icons.copy,
                          size: 16,
                        ),
                        label: Text(_copiedCode ? 'Copied' : 'Copy Code'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (verificationTarget != null &&
                  verificationTarget.isNotEmpty) ...[
                Text(
                  'Verification URL:',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: SelectableText(
                    verificationTarget,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () =>
                      _openBrowser(Uri.parse(verificationTarget)),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Open Browser'),
                ),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  const SteppedThinkingSpinner(size: 16),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _statusText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (_phase == _SsoDialogPhase.complete) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.green.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      color: Colors.green,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Signed in to ${widget.providerConfig.displayName}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatExpiry(_tokens?.expiresAt),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (_phase == _SsoDialogPhase.error) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SelectableText(
                        _errorMessage ?? 'SSO authentication failed.',
                        style: TextStyle(color: theme.colorScheme.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_phase == _SsoDialogPhase.starting ||
            _phase == _SsoDialogPhase.pending)
          TextButton(
            onPressed: () => Navigator.of(context).pop(null),
            child: const Text('Cancel'),
          ),
        if (_phase == _SsoDialogPhase.error) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(null),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: _startFlow,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Retry'),
          ),
        ],
        if (_phase == _SsoDialogPhase.complete)
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(_tokens),
            icon: const Icon(Icons.check, size: 16),
            label: const Text('Done'),
          ),
      ],
    );
  }
}

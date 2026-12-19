import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';
import '../../playground_controller.dart';
import '../services/flutter_token_store.dart';
import '../services/foundry/foundry_process.dart';
import '../services/model_pricing_service.dart';
import '../services/embedded_llm/embedded_llm_driver.dart';
import 'claude_code_config_panel.dart';
import 'embedded_llm/embedded_model_picker_widget.dart';
import 'sso_login_dialog.dart';

/// Reusable widget for base LLM configuration: Provider, Model (with autocomplete),
/// Authentication (API Key or OAuth SSO), Base URL, Fetch/Refresh Models button,
/// and Test Connection button.
class LlmConfigForm extends StatefulWidget {
  final LlmProvider provider;
  final ValueChanged<LlmProvider> onProviderChanged;
  final TextEditingController modelCtrl;
  final TextEditingController apiKeyCtrl;
  final TextEditingController baseUrlCtrl;
  final AuthMethod authMethod;
  final ValueChanged<AuthMethod>? onAuthMethodChanged;
  final String? oauthProviderId;
  final ValueChanged<String?>? onOAuthProviderIdChanged;
  final OAuthProviderConfig? oauthConfig;
  final OAuthService? oauthService;
  final Future<bool> Function(Uri uri)? onLaunchUrl;
  final TextEditingController? reasoningEffortCtrl;
  final TextEditingController? claudeCliPathCtrl;
  final TextEditingController? claudeAdditionalDirsCtrl;
  final String claudePermissionMode;
  final ValueChanged<String>? onClaudePermissionModeChanged;
  final bool shareTealKitMcp;
  final ValueChanged<bool>? onShareTealKitMcpChanged;
  final PlaygroundController? controller;

  const LlmConfigForm({
    super.key,
    required this.provider,
    required this.onProviderChanged,
    required this.modelCtrl,
    required this.apiKeyCtrl,
    required this.baseUrlCtrl,
    this.authMethod = AuthMethod.apiKey,
    this.onAuthMethodChanged,
    this.oauthProviderId,
    this.onOAuthProviderIdChanged,
    this.oauthConfig,
    this.oauthService,
    this.onLaunchUrl,
    this.reasoningEffortCtrl,
    this.claudeCliPathCtrl,
    this.claudeAdditionalDirsCtrl,
    this.claudePermissionMode = 'default',
    this.onClaudePermissionModeChanged,
    this.shareTealKitMcp = false,
    this.onShareTealKitMcpChanged,
    this.controller,
  });

  /// Returns the default base endpoint URL for hosted providers with a fixed
  /// canonical API endpoint, or an empty string for user-hosted/custom ones.
  static String defaultBaseUrlForProvider(LlmProvider provider) {
    switch (provider) {
      case LlmProvider.openai:
        return 'https://api.openai.com/v1';
      case LlmProvider.claude:
        return 'https://api.anthropic.com';
      case LlmProvider.gemini:
        return 'https://generativelanguage.googleapis.com/v1beta';
      case LlmProvider.mistral:
        return 'https://api.mistral.ai/v1';
      case LlmProvider.ollama:
      case LlmProvider.openaiCompatible:
      case LlmProvider.embedded:
      case LlmProvider.claudeCode:
      case LlmProvider.none:
        return '';
    }
  }

  /// Returns the hint text shown in the Base Endpoint URL field for [provider].
  static String baseUrlHintForProvider(LlmProvider provider) {
    final defaultUrl = defaultBaseUrlForProvider(provider);
    if (defaultUrl.isNotEmpty) {
      return defaultUrl;
    }
    return 'e.g. https://api.example.com/v1 or http://localhost:11434/api';
  }

  @override
  State<LlmConfigForm> createState() => _LlmConfigFormState();
}

class _LlmConfigFormState extends State<LlmConfigForm> {
  bool _fetchingModels = false;
  bool _testingLlm = false;
  bool _loadingModel = false;
  List<String> _fetchedModels = [];

  ModelPriceInfo? _currentModelPrice;
  bool _loadingPrice = false;
  final Map<String, ModelPriceInfo> _cachedPriceMap = {};
  final Set<String> _pendingPriceFetches = {};
  StoredTokens? _ssoTokens;
  bool _checkingSsoStatus = false;
  TextEditingController? _localReasoningEffortCtrl;
  TextEditingController? _localClaudeCliPathCtrl;
  TextEditingController? _localClaudeAdditionalDirsCtrl;

  TextEditingController get _effectiveReasoningEffortCtrl =>
      widget.reasoningEffortCtrl ??
      (_localReasoningEffortCtrl ??= TextEditingController());
  TextEditingController get _effectiveClaudeCliPathCtrl =>
      widget.claudeCliPathCtrl ??
      (_localClaudeCliPathCtrl ??= TextEditingController());
  TextEditingController get _effectiveClaudeAdditionalDirsCtrl =>
      widget.claudeAdditionalDirsCtrl ??
      (_localClaudeAdditionalDirsCtrl ??= TextEditingController());

  final Map<LlmProvider, List<String>> _defaultModels = const {
    LlmProvider.openai: [
      'gpt-5.2',
      'gpt-5',
      'gpt-5-mini',
      'gpt-4.1',
      'gpt-4.1-mini',
      'gpt-4o',
      'gpt-4o-mini',
      'o4-mini',
      'o3-mini',
    ],
    LlmProvider.claude: [
      'claude-haiku-5-5',
      'claude-opus-4-7',
      'claude-sonnet-4-6',
      'claude-opus-4-6',
      'claude-haiku-4-5',
    ],
    LlmProvider.gemini: [
      'gemini-3.8-flash',
      'gemini-3.8-pro',
      'gemini-3-flash-preview',
      'gemini-3-pro-preview',
      'gemini-2.5-flash',
      'gemini-2.5-pro',
    ],
    LlmProvider.mistral: [
      'mistral-large-latest',
      'pixtral-large-latest',
      'codestral-latest',
      'open-mixtral-8x22b',
    ],
    LlmProvider.ollama: [],
    LlmProvider.openaiCompatible: [],
  };

  List<String> _getModelsForProvider(LlmProvider provider) {
    return _defaultModels[provider] ?? [];
  }

  @override
  void initState() {
    super.initState();
    if (widget.provider == LlmProvider.embedded &&
        !EmbeddedLlmRegistry.isAvailable) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onProviderChanged(LlmProvider.none);
        }
      });
    }
    _applyDefaultBaseUrlIfNeeded();
    widget.modelCtrl.addListener(_onModelCtrlChanged);
    widget.baseUrlCtrl.addListener(_onBaseUrlChanged);
    ModelPricingService.prefetchCatalog().then((_) {
      if (mounted) {
        _refreshCurrentPriceAsync();
      }
    });
    _refreshCurrentPriceAsync();
    if (widget.authMethod != AuthMethod.apiKey) {
      _refreshSsoStatus();
    }
    final trimmedUrl = widget.baseUrlCtrl.text.trim().toLowerCase();
    final isLocalUrl =
        trimmedUrl.contains('localhost') || trimmedUrl.contains('127.0.0.1');
    if (_fetchedModels.isEmpty &&
        (widget.apiKeyCtrl.text.trim().isNotEmpty ||
            widget.provider == LlmProvider.ollama ||
            isLocalUrl)) {
      _fetchAvailableModels(silent: true);
    }
  }

  @override
  void dispose() {
    widget.modelCtrl.removeListener(_onModelCtrlChanged);
    widget.baseUrlCtrl.removeListener(_onBaseUrlChanged);
    _localReasoningEffortCtrl?.dispose();
    _localClaudeCliPathCtrl?.dispose();
    _localClaudeAdditionalDirsCtrl?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LlmConfigForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.provider != oldWidget.provider) {
      _applyDefaultBaseUrlIfNeeded();
      _cachedPriceMap.clear();
      _refreshCurrentPriceAsync();
    }
    if (widget.modelCtrl != oldWidget.modelCtrl) {
      oldWidget.modelCtrl.removeListener(_onModelCtrlChanged);
      widget.modelCtrl.addListener(_onModelCtrlChanged);
      _refreshCurrentPriceAsync();
    }
    if (widget.baseUrlCtrl != oldWidget.baseUrlCtrl) {
      oldWidget.baseUrlCtrl.removeListener(_onBaseUrlChanged);
      widget.baseUrlCtrl.addListener(_onBaseUrlChanged);
      _refreshCurrentPriceAsync();
    }
    if (widget.provider != oldWidget.provider ||
        widget.authMethod != oldWidget.authMethod ||
        widget.oauthProviderId != oldWidget.oauthProviderId ||
        widget.oauthConfig != oldWidget.oauthConfig) {
      _refreshSsoStatus();
    }
  }

  OAuthProviderConfig? get _resolvedOAuthConfig =>
      widget.oauthConfig ??
      (widget.oauthProviderId != null
          ? OAuthProviderConfig.presetFor(widget.oauthProviderId!)
          : null);

  Future<void> _refreshSsoStatus() async {
    final cfg = _resolvedOAuthConfig;
    if (widget.authMethod == AuthMethod.apiKey || cfg == null) {
      if (_ssoTokens != null || _checkingSsoStatus) {
        setState(() {
          _ssoTokens = null;
          _checkingSsoStatus = false;
        });
      }
      return;
    }
    setState(() => _checkingSsoStatus = true);
    try {
      final service = widget.oauthService ?? FlutterAuthRegistry.oauthService;
      final tokens = await service.getStoredTokens(cfg);
      if (mounted && _resolvedOAuthConfig?.id == cfg.id) {
        setState(() {
          _ssoTokens = tokens;
          _checkingSsoStatus = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _ssoTokens = null;
          _checkingSsoStatus = false;
        });
      }
    }
  }

  Future<void> _openSsoSignIn(OAuthProviderConfig cfg) async {
    FlutterAuthRegistry.ensureInitialized();
    final service = widget.oauthService ?? FlutterAuthRegistry.oauthService;
    final tokens = await SsoLoginDialog.show(
      context,
      providerConfig: cfg,
      authMethod: widget.authMethod,
      oauthService: service,
      onLaunchUrl: widget.onLaunchUrl,
    );
    if (!mounted) return;
    if (tokens != null) {
      setState(() => _ssoTokens = tokens);
    } else {
      await _refreshSsoStatus();
    }
  }

  Future<void> _signOutSso(OAuthProviderConfig cfg) async {
    final service = widget.oauthService ?? FlutterAuthRegistry.oauthService;
    await service.logout(cfg);
    if (!mounted) return;
    setState(() => _ssoTokens = null);
  }

  void _onModelCtrlChanged() {
    _refreshCurrentPriceAsync();
  }

  void _onBaseUrlChanged() {
    _refreshCurrentPriceAsync();
  }

  bool _isMultimodalModel(String model) {
    final lower = model.toLowerCase();
    return lower.contains('vision') ||
        lower.contains('vl') ||
        lower.contains('image') ||
        lower.contains('4o') ||
        lower.contains('gpt-4.1') ||
        lower.contains('gpt-5') ||
        lower.contains('o3') ||
        lower.contains('o4') ||
        lower.contains('gemini') ||
        lower.contains('claude-') ||
        lower.contains('pixtral');
  }

  ModelPriceInfo? _getPriceForOption(String model) {
    if (_cachedPriceMap.containsKey(model)) {
      return _cachedPriceMap[model];
    }
    final cached = ModelPricingService.getCachedPrice(
      widget.provider,
      model,
      baseUrl: widget.baseUrlCtrl.text,
    );
    if (cached != null) {
      _cachedPriceMap[model] = cached;
      return cached;
    }
    if (!_pendingPriceFetches.contains(model)) {
      _pendingPriceFetches.add(model);
      final cfg = LlmConfig(
        provider: widget.provider,
        model: model,
        baseUrl: widget.baseUrlCtrl.text,
        apiKey: widget.apiKeyCtrl.text,
      );
      ModelPricingService.fetchPrice(cfg)
          .then((info) {
            if (mounted) {
              setState(() {
                _cachedPriceMap[model] = info;
                _pendingPriceFetches.remove(model);
              });
            }
          })
          .catchError((_) {
            _pendingPriceFetches.remove(model);
          });
    }
    return null;
  }

  String? _formatDropdownBadge(ModelPriceInfo? pricing) {
    if (pricing == null) return null;
    final hasPrice =
        pricing.hasPricing &&
        (pricing.inputPer1MUsd > 0 || pricing.outputPer1MUsd > 0);
    final ctx = pricing.formattedContextWindow;

    if (pricing.isFree) {
      return ctx != null ? 'Free · $ctx' : 'Free';
    }

    if (hasPrice && ctx != null) {
      return '$ctx · \$${pricing.inputPer1MUsd.toStringAsFixed(2)} / \$${pricing.outputPer1MUsd.toStringAsFixed(2)}';
    } else if (hasPrice) {
      return '\$${pricing.inputPer1MUsd.toStringAsFixed(2)} / \$${pricing.outputPer1MUsd.toStringAsFixed(2)}';
    } else if (ctx != null) {
      return '$ctx ctx';
    }
    return null;
  }

  Future<void> _refreshCurrentPriceAsync({bool force = false}) async {
    final currentModel = widget.modelCtrl.text.trim();
    if (currentModel.isEmpty && widget.provider != LlmProvider.embedded) {
      if (_currentModelPrice != null) {
        setState(() => _currentModelPrice = null);
      }
      return;
    }

    if (!force) {
      final cached = ModelPricingService.getCachedPrice(
        widget.provider,
        currentModel,
        baseUrl: widget.baseUrlCtrl.text,
      );
      if (cached != null && cached != _currentModelPrice) {
        setState(() => _currentModelPrice = cached);
      }
    }

    setState(() => _loadingPrice = true);
    try {
      final cfg = LlmConfig(
        provider: widget.provider,
        model: currentModel,
        baseUrl: widget.baseUrlCtrl.text,
        apiKey: widget.apiKeyCtrl.text,
      );
      final price = force
          ? await ModelPricingService.forceRefreshPrice(cfg)
          : await ModelPricingService.fetchPrice(cfg);
      if (mounted && widget.modelCtrl.text.trim() == currentModel) {
        setState(() {
          _currentModelPrice = price;
          _loadingPrice = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingPrice = false);
      }
    }
  }

  Widget _buildModelPricingBanner(BuildContext context) {
    final pricing = _currentModelPrice;
    if (pricing == null) return const SizedBox.shrink();

    final hasPrice =
        pricing.hasPricing &&
        (pricing.inputPer1MUsd > 0 || pricing.outputPer1MUsd > 0);
    final hasCtx = pricing.contextWindow != null && pricing.contextWindow! > 0;
    final isFree = pricing.isFree;

    if (!hasPrice && !hasCtx && !isFree) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF2C241B) : const Color(0xFFFFF3E0);
    final borderColor = isDark
        ? const Color(0xFF5D4037)
        : const Color(0xFFFFCC80);
    final primaryTextColor = isDark
        ? const Color(0xFFFFE0B2)
        : const Color(0xFF4E342E);
    final secondaryTextColor = isDark
        ? const Color(0xFFFFCC80)
        : const Color(0xFF6D4C41);

    final lastFetch = ModelPricingService.lastLiveFetchTime;
    String sourceLabel;
    if (isFree) {
      sourceLabel = 'local';
    } else if (!pricing.isLive) {
      sourceLabel = 'cached';
    } else if (lastFetch == null) {
      sourceLabel = 'live';
    } else {
      final diff = DateTime.now().difference(lastFetch);
      if (diff.inMinutes < 1) {
        sourceLabel = 'live · just now';
      } else if (diff.inHours < 1) {
        sourceLabel = 'live · ${diff.inMinutes}m ago';
      } else if (diff.inHours < 24) {
        sourceLabel = 'live · ${diff.inHours}h ago';
      } else {
        sourceLabel = 'live · ${diff.inDays}d ago';
      }
    }

    final ctxText = pricing.formattedContextWindow != null
        ? ' · Context: ${pricing.formattedContextWindow}'
        : '';

    Widget content;
    if (isFree) {
      content = Text(
        'Free / Local Model ($sourceLabel)$ctxText\n'
        'Input: Free (\$0.00)  /  Output: Free (\$0.00)',
        style: TextStyle(fontSize: 12, height: 1.35, color: secondaryTextColor),
      );
    } else if (hasPrice) {
      final inEur = ModelPricingService.toEur(pricing.inputPer1MUsd);
      final outEur = ModelPricingService.toEur(pricing.outputPer1MUsd);
      content = Text(
        'Price / 1M tokens ($sourceLabel)$ctxText\n'
        'Input:   \$${pricing.inputPer1MUsd.toStringAsFixed(2)}  /  €${inEur.toStringAsFixed(2)}\n'
        'Output: \$${pricing.outputPer1MUsd.toStringAsFixed(2)}  /  €${outEur.toStringAsFixed(2)}',
        style: TextStyle(fontSize: 12, height: 1.35, color: secondaryTextColor),
      );
    } else {
      content = Text(
        'Context window: ${pricing.formattedContextWindow} ($sourceLabel)\n'
        'Price information not available for this model',
        style: TextStyle(fontSize: 12, height: 1.35, color: secondaryTextColor),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              hasPrice ? Icons.attach_money : Icons.tune_rounded,
              size: 16,
              color: primaryTextColor,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: content),
          SizedBox(
            width: 28,
            height: 28,
            child: _loadingPrice
                ? Padding(
                    padding: const EdgeInsets.all(6),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: primaryTextColor,
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    tooltip: 'Refresh live price and context',
                    icon: Icon(Icons.refresh, color: primaryTextColor),
                    onPressed: () => _refreshCurrentPriceAsync(force: true),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _applyDefaultBaseUrlIfNeeded() async {
    if (widget.baseUrlCtrl.text.trim().isEmpty) {
      final defaultUrl = LlmConfigForm.defaultBaseUrlForProvider(
        widget.provider,
      );
      if (defaultUrl.isNotEmpty) {
        widget.baseUrlCtrl.text = defaultUrl;
      }
    }
  }

  bool get showBaseUrl {
    return widget.provider != LlmProvider.none &&
        widget.provider != LlmProvider.embedded;
  }

  Future<void> _testLlmConnection() async {
    setState(() => _testingLlm = true);

    try {
      if (widget.authMethod != AuthMethod.apiKey) {
        if (widget.oauthService != null) {
          LLMService.oauthService = widget.oauthService;
        } else {
          FlutterAuthRegistry.ensureInitialized();
        }
      }
      final testConfig = LlmConfig(
        provider: widget.provider,
        model: widget.modelCtrl.text.trim(),
        apiKey: widget.apiKeyCtrl.text.trim(),
        baseUrl: widget.baseUrlCtrl.text.trim(),
        temperature: 0.2,
        maxTokens: 10,
        authMethod: widget.authMethod,
        oauthProviderId: widget.oauthProviderId ?? _resolvedOAuthConfig?.id,
        oauthConfig: widget.oauthConfig,
      );

      final response = await LLMService.generate(
        config: testConfig,
        messages: [
          ChatMessage(
            id: 'test-conn',
            role: ChatRole.user,
            content: 'Respond with the single word "OK" if you can hear me.',
            timestamp: DateTime.now(),
          ),
        ],
        tools: [],
      );

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: const [
              Icon(Icons.check_circle, color: Colors.green),
              SizedBox(width: 8),
              Expanded(child: Text('Connection Successful')),
            ],
          ),
          content: Text(
            'Provider responded! Model reply:\n\n"${response.text.trim()}"',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: const [
              Icon(Icons.error_outline, color: Colors.red),
              SizedBox(width: 8),
              Expanded(child: Text('Connection Failed')),
            ],
          ),
          content: Text(e.toString()),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _testingLlm = false);
      }
    }
  }

  Future<List<String>> _fetchAvailableModels({bool silent = false}) async {
    if (_fetchingModels) return _fetchedModels;
    setState(() => _fetchingModels = true);
    try {
      final provider = widget.provider;
      final baseUrl = widget.baseUrlCtrl.text.trim();
      final apiKey = widget.apiKeyCtrl.text.trim();
      final List<String> list = [];

      if (widget.authMethod != AuthMethod.apiKey) {
        if (widget.oauthService != null) {
          LLMService.oauthService = widget.oauthService;
        } else {
          FlutterAuthRegistry.ensureInitialized();
        }
      }
      final effectiveOAuthProviderId =
          widget.oauthProviderId ?? _resolvedOAuthConfig?.id;
      if (provider == LlmProvider.ollama) {
        list.addAll(
          await LLMService.fetchModels(
            LlmConfig(
              provider: provider,
              model: '',
              apiKey: apiKey,
              baseUrl: baseUrl,
              authMethod: widget.authMethod,
              oauthProviderId: effectiveOAuthProviderId,
              oauthConfig: widget.oauthConfig,
            ),
          ),
        );
      } else {
        var resolvedBaseUrl = baseUrl;
        if (resolvedBaseUrl.isEmpty &&
            provider == LlmProvider.openaiCompatible &&
            defaultTargetPlatform == TargetPlatform.windows) {
          final activeFoundry = await getFoundryActiveUrl();
          if (activeFoundry != null) {
            resolvedBaseUrl = activeFoundry;
          }
        }

        // On Windows with Foundry / local server, check CLI cached models first
        if (defaultTargetPlatform == TargetPlatform.windows &&
            (resolvedBaseUrl.contains('58101') ||
                resolvedBaseUrl.contains('127.0.0.1') ||
                resolvedBaseUrl.contains('localhost'))) {
          final cached = await getFoundryCachedModels();
          if (cached.isNotEmpty) {
            list.addAll(cached);
          }
        }

        if (list.isEmpty) {
          list.addAll(
            await LLMService.fetchModels(
              LlmConfig(
                provider: provider,
                model: '',
                apiKey: apiKey,
                baseUrl: resolvedBaseUrl,
                authMethod: widget.authMethod,
                oauthProviderId: effectiveOAuthProviderId,
                oauthConfig: widget.oauthConfig,
              ),
            ),
          );
        }
      }

      if (mounted) {
        setState(() {
          _fetchedModels = list;
          if (list.isNotEmpty && widget.modelCtrl.text.trim().isEmpty) {
            widget.modelCtrl.text = list.first;
          }
        });
      }
      return list;
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red.shade800),
        );
      }
      return _fetchedModels;
    } finally {
      if (mounted) {
        setState(() => _fetchingModels = false);
      }
    }
  }

  Future<void> _loadCurrentModel() async {
    final modelName = widget.modelCtrl.text.trim();
    if (modelName.isEmpty) return;

    setState(() => _loadingModel = true);
    try {
      final isFoundry =
          defaultTargetPlatform == TargetPlatform.windows &&
          (widget.baseUrlCtrl.text.contains('58101') ||
              widget.baseUrlCtrl.text.contains('127.0.0.1') ||
              widget.baseUrlCtrl.text.contains('localhost'));

      if (isFoundry) {
        final success = await loadFoundryModel(modelName);
        if (!mounted) return;
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Model "$modelName" loaded successfully into Foundry memory.',
              ),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Failed to load "$modelName". Verify name or run: foundry model load "$modelName"',
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
      } else {
        await _testLlmConnection();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error loading model: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loadingModel = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);
    final availableProviders = LlmProvider.values.where((p) {
      if (p == LlmProvider.embedded && !EmbeddedLlmRegistry.isAvailable) {
        return false;
      }
      if (p == LlmProvider.claudeCode && !isDesktop) {
        return false;
      }
      return true;
    }).toList();

    final effectiveProvider = availableProviders.contains(widget.provider)
        ? widget.provider
        : LlmProvider.none;

    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<LlmProvider>(
          key: ValueKey(effectiveProvider),
          initialValue: effectiveProvider,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Provider',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: availableProviders.map((provider) {
            return DropdownMenuItem(
              value: provider,
              child: Text(
                provider.displayName,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            );
          }).toList(),
          onChanged: (val) {
            if (val != null && val != widget.provider) {
              widget.onProviderChanged(val);
              widget.baseUrlCtrl.text =
                  LlmConfigForm.defaultBaseUrlForProvider(val);
              widget.modelCtrl.clear();
              if (widget.oauthConfig == null) {
                widget.onOAuthProviderIdChanged?.call(null);
                if (widget.authMethod != AuthMethod.apiKey) {
                  widget.onAuthMethodChanged?.call(AuthMethod.apiKey);
                }
              }
              setState(() {
                _fetchedModels = [];
                _cachedPriceMap.clear();
                _currentModelPrice = null;
              });
            }
          },
        ),
        const SizedBox(height: 12),
        if (widget.provider != LlmProvider.none &&
            widget.provider != LlmProvider.embedded &&
            widget.provider != LlmProvider.claudeCode) ...[
          // Base Endpoint Url
          if (showBaseUrl) ...[
            TextFormField(
              controller: widget.baseUrlCtrl,
              decoration: InputDecoration(
                labelText: 'Base Endpoint URL (optional)',
                hintText: LlmConfigForm.baseUrlHintForProvider(widget.provider),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) {
                if (_fetchedModels.isNotEmpty) {
                  setState(() => _fetchedModels = []);
                }
              },
            ),
            const SizedBox(height: 12),
          ],

          // Authentication Method Selector & Credentials
          if (widget.onAuthMethodChanged != null &&
              widget.provider != LlmProvider.ollama &&
              (widget.oauthConfig != null ||
                  widget.authMethod != AuthMethod.apiKey)) ...[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Authentication',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('API Key'),
                      selected: widget.authMethod == AuthMethod.apiKey,
                      onSelected: (selected) {
                        if (selected) {
                          widget.onAuthMethodChanged!(AuthMethod.apiKey);
                        }
                      },
                    ),
                    ChoiceChip(
                      label: const Text('SSO Login'),
                      selected: widget.authMethod != AuthMethod.apiKey,
                      onSelected: (selected) {
                        if (selected) {
                          final preset = widget.oauthConfig;
                          if (preset != null) {
                            widget.onOAuthProviderIdChanged?.call(preset.id);
                          }
                          widget.onAuthMethodChanged!(
                            AuthMethod.oauthDeviceCode,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],

          if (widget.authMethod == AuthMethod.apiKey) ...[
            // API Key
            TextFormField(
              controller: widget.apiKeyCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'API Key',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
          ] else ...[
            _buildSsoAuthCard(context),
            const SizedBox(height: 12),
          ],

          // Model Selection: Always a Dropdown / Picker with Inline Reload
          Builder(
            builder: (context) {
              final defaultOpts = _getModelsForProvider(widget.provider);
              final models = _fetchedModels.isNotEmpty
                  ? _fetchedModels
                  : defaultOpts;
              final isFoundry =
                  defaultTargetPlatform == TargetPlatform.windows &&
                  (widget.baseUrlCtrl.text.contains('58101') ||
                      widget.baseUrlCtrl.text.contains('127.0.0.1') ||
                      widget.baseUrlCtrl.text.contains('localhost'));

              final hasSelection = widget.modelCtrl.text.trim().isNotEmpty;
              final displayText = hasSelection
                  ? widget.modelCtrl.text.trim()
                  : 'Select or search model...';

              final helperText = models.isNotEmpty
                  ? '${models.length} models loaded. Tap to choose or search.'
                  : 'Tap reload to fetch models from endpoint, or tap to search/enter custom name.';

              final modelWidget = InkWell(
                onTap: () => _openModelSearchPicker(context, models),
                borderRadius: BorderRadius.circular(4),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Model Name',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    helperText: helperText,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: _fetchingModels
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded, size: 20),
                          tooltip: 'Fetch / Reload models from endpoint',
                          onPressed: _fetchingModels
                              ? null
                              : _fetchAvailableModels,
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_drop_down, size: 22),
                          tooltip: 'Select model',
                          onPressed: () =>
                              _openModelSearchPicker(context, models),
                        ),
                      ],
                    ),
                  ),
                  child: Text(
                    displayText,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: hasSelection
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: hasSelection
                          ? Theme.of(context).textTheme.bodyMedium?.color
                          : Theme.of(context).hintColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              );

              // Load button: ONLY shown for Windows local Foundry
              if (isFoundry) {
                final loadButton = FilledButton.tonalIcon(
                  onPressed: _loadingModel ? null : _loadCurrentModel,
                  icon: _loadingModel
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_circle_outline, size: 16),
                  label: Text(
                    _loadingModel ? 'Loading...' : 'Load into Foundry',
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 15,
                    ),
                  ),
                );

                return LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth <= 450) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          modelWidget,
                          const SizedBox(height: 8),
                          loadButton,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: modelWidget),
                        const SizedBox(width: 8),
                        loadButton,
                      ],
                    );
                  },
                );
              }

              return modelWidget;
            },
          ),
          _buildModelPricingBanner(context),
          const SizedBox(height: 12),

          // Action Buttons: Fetch and Test
          Row(
            spacing: 12,
            children: [
              if (widget.provider == LlmProvider.ollama ||
                  widget.provider == LlmProvider.openai ||
                  widget.provider == LlmProvider.claude ||
                  widget.provider == LlmProvider.gemini ||
                  widget.provider == LlmProvider.mistral ||
                  widget.provider == LlmProvider.openaiCompatible)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _fetchingModels ? null : _fetchAvailableModels,
                    icon: _fetchingModels
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync, size: 16),
                    label: Text(
                      _fetchedModels.isEmpty
                          ? 'Fetch Available Models'
                          : 'Refresh Models (${_fetchedModels.length})',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testingLlm ? null : _testLlmConnection,
                  icon: _testingLlm
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering, size: 16),
                  label: const Text(
                    'Test Connection',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (effectiveProvider == LlmProvider.claudeCode) ...[
          ClaudeCodeConfigPanel(
            modelCtrl: widget.modelCtrl,
            reasoningEffortCtrl: _effectiveReasoningEffortCtrl,
            claudeCliPathCtrl: _effectiveClaudeCliPathCtrl,
            claudeAdditionalDirsCtrl: _effectiveClaudeAdditionalDirsCtrl,
            claudePermissionMode: widget.claudePermissionMode,
            onClaudePermissionModeChanged: widget.onClaudePermissionModeChanged,
            shareTealKitMcp: widget.shareTealKitMcp,
            onShareTealKitMcpChanged: widget.onShareTealKitMcpChanged,
            controller: widget.controller,
          ),
        ],
        if (effectiveProvider == LlmProvider.embedded &&
            EmbeddedLlmRegistry.isAvailable) ...[
          EmbeddedModelPickerWidget(
            selectedFilename: widget.modelCtrl.text,
            onFilenameSelected: (val) {
              setState(() {
                widget.modelCtrl.text = val;
              });
            },
          ),
        ],
      ],
    );
  }

  Widget _buildSsoAuthCard(BuildContext context) {
    final theme = Theme.of(context);
    final cfg = _resolvedOAuthConfig;

    if (cfg == null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.4,
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No built-in SSO preset for ${widget.provider.displayName}. '
                    'Switch back to API Key or pass a custom OAuthProviderConfig.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            if (widget.onAuthMethodChanged != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => widget.onAuthMethodChanged!(AuthMethod.apiKey),
                child: const Text('Switch to API Key'),
              ),
            ],
          ],
        ),
      );
    }

    final hasTokens = _ssoTokens != null;
    final isExpired = _ssoTokens?.isExpired ?? false;
    final isSignedIn = hasTokens && !isExpired;
    final statusIcon = _checkingSsoStatus
        ? Icons.hourglass_top
        : (isSignedIn
              ? Icons.verified_user
              : (hasTokens
                    ? Icons.warning_amber_rounded
                    : Icons.lock_outline));
    final statusColor = isSignedIn
        ? Colors.green
        : (hasTokens ? Colors.orange : theme.colorScheme.onSurfaceVariant);
    final statusText = _checkingSsoStatus
        ? 'Checking saved SSO session...'
        : (isSignedIn
              ? 'Signed in (${cfg.displayName})'
              : (hasTokens
                    ? 'Session expired (${cfg.displayName}) — sign in again'
                    : 'Not signed in (${cfg.displayName})'));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isSignedIn
            ? Colors.green.withValues(alpha: 0.08)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isSignedIn
              ? Colors.green.withValues(alpha: 0.45)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(statusIcon, size: 18, color: statusColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusText,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isSignedIn ? Colors.green.shade700 : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _openSsoSignIn(cfg),
                icon: const Icon(Icons.login, size: 16),
                label: Text(isSignedIn ? 'Re-authenticate' : 'Sign in with SSO'),
              ),
              if (hasTokens)
                OutlinedButton.icon(
                  onPressed: () => _signOutSso(cfg),
                  icon: const Icon(Icons.logout, size: 16),
                  label: const Text('Sign Out'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _openModelSearchPicker(BuildContext context, List<String> models) {
    final isMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    if (isMobile) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _ModelSearchPickerSheet(
          models: models,
          initialSelected: widget.modelCtrl.text,
          onSelected: (model) {
            setState(() {
              widget.modelCtrl.text = model;
            });
            Navigator.of(ctx).pop();
          },
          onReload: _fetchAvailableModels,
          isMultimodalModel: _isMultimodalModel,
          getPriceForOption: _getPriceForOption,
          formatDropdownBadge: _formatDropdownBadge,
        ),
      );
    } else {
      final size = MediaQuery.of(context).size;
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (size.width * 0.75).clamp(520.0, 850.0),
              maxHeight: (size.height * 0.75).clamp(480.0, 750.0),
            ),
            child: _ModelSearchPickerDialog(
              models: models,
              initialSelected: widget.modelCtrl.text,
              onSelected: (model) {
                setState(() {
                  widget.modelCtrl.text = model;
                });
                Navigator.of(ctx).pop();
              },
              onReload: _fetchAvailableModels,
              isMultimodalModel: _isMultimodalModel,
              getPriceForOption: _getPriceForOption,
              formatDropdownBadge: _formatDropdownBadge,
            ),
          ),
        ),
      );
    }
  }
}

class _ModelSearchPickerContent extends StatefulWidget {
  final List<String> models;
  final String initialSelected;
  final ValueChanged<String> onSelected;
  final Future<List<String>> Function()? onReload;
  final bool Function(String) isMultimodalModel;
  final ModelPriceInfo? Function(String) getPriceForOption;
  final String? Function(ModelPriceInfo?) formatDropdownBadge;
  final VoidCallback? onClose;

  const _ModelSearchPickerContent({
    required this.models,
    required this.initialSelected,
    required this.onSelected,
    this.onReload,
    required this.isMultimodalModel,
    required this.getPriceForOption,
    required this.formatDropdownBadge,
    this.onClose,
  });

  @override
  State<_ModelSearchPickerContent> createState() =>
      _ModelSearchPickerContentState();
}

class _ModelSearchPickerContentState extends State<_ModelSearchPickerContent> {
  final TextEditingController _searchCtrl = TextEditingController();
  late List<String> _currentModels;
  bool _isReloading = false;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _currentModels = List.from(widget.models);
    if (_currentModels.isEmpty && widget.onReload != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handleReload();
        }
      });
    }
  }

  Future<void> _handleReload() async {
    if (widget.onReload == null || _isReloading) return;
    setState(() => _isReloading = true);
    try {
      final updated = await widget.onReload!();
      if (mounted) {
        setState(() {
          _currentModels = List.from(updated);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isReloading = false);
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final badgeColor = isDark
        ? const Color(0xFFFFB74D)
        : const Color(0xFFE65100);

    final filtered = _filter.isEmpty
        ? _currentModels
        : _currentModels
              .where((m) => m.toLowerCase().contains(_filter.toLowerCase()))
              .toList();

    final showCustomOption =
        _filter.trim().isNotEmpty &&
        !_currentModels.any(
          (m) => m.toLowerCase() == _filter.trim().toLowerCase(),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              const Icon(Icons.psychology_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isReloading
                      ? 'Select Model (Loading...)'
                      : 'Select Model (${_currentModels.length} available)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (widget.onReload != null)
                IconButton(
                  icon: _isReloading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 20),
                  tooltip: 'Reload models from endpoint',
                  onPressed: _isReloading ? null : _handleReload,
                ),
              if (widget.onClose != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: widget.onClose,
                ),
            ],
          ),
        ),
        // Search field
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            controller: _searchCtrl,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Search models...',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _filter.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () {
                        setState(() {
                          _searchCtrl.clear();
                          _filter = '';
                        });
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            onChanged: (val) {
              setState(() {
                _filter = val;
              });
            },
          ),
        ),
        const SizedBox(height: 6),
        if (_isReloading && _currentModels.isNotEmpty)
          const LinearProgressIndicator(minHeight: 2),
        const Divider(height: 1),
        // Custom model entry option if search text doesn't match list
        if (showCustomOption) ...[
          Material(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.25),
            child: ListTile(
              dense: true,
              leading: const Icon(
                Icons.add_circle_outline,
                color: Colors.blueAccent,
              ),
              title: Text(
                'Use custom: "${_filter.trim()}"',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('Select to enter this model name manually'),
              onTap: () => widget.onSelected(_filter.trim()),
            ),
          ),
          const Divider(height: 1),
        ],
        // Models list
        Flexible(
          child: filtered.isEmpty && !showCustomOption
              ? Padding(
                  padding: const EdgeInsets.all(28.0),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isReloading) ...[
                          const SizedBox(
                            width: 32,
                            height: 32,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Loading available models...',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Connecting to endpoint and fetching model catalog...',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ] else ...[
                          Icon(
                            _currentModels.isEmpty
                                ? Icons.cloud_download_outlined
                                : Icons.search_off_rounded,
                            size: 40,
                            color: Colors.grey,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _currentModels.isEmpty
                                ? 'No models loaded yet'
                                : 'No models found matching "${_filter.trim()}"',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _currentModels.isEmpty
                                ? 'Tap reload to fetch models from the endpoint, or type a custom name in the search box above.'
                                : 'You can type this name in the search bar and select "Use custom" to use it.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                          if (_currentModels.isEmpty &&
                              widget.onReload != null) ...[
                            const SizedBox(height: 16),
                            FilledButton.tonalIcon(
                              onPressed: _isReloading ? null : _handleReload,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Reload Models'),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final model = filtered[index];
                    final isSelected = model == widget.initialSelected;
                    final pricing = widget.getPriceForOption(model);
                    final isMulti = widget.isMultimodalModel(model);
                    final badgeText = widget.formatDropdownBadge(pricing);

                    return ListTile(
                      dense: true,
                      selected: isSelected,
                      title: Text(
                        model,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w500,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isMulti) ...[
                            const Icon(
                              Icons.visibility_outlined,
                              size: 15,
                              color: Colors.blueAccent,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (badgeText != null) ...[
                            Text(
                              badgeText,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: badgeColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (isSelected)
                            const Icon(
                              Icons.check,
                              size: 18,
                              color: Colors.green,
                            ),
                        ],
                      ),
                      onTap: () => widget.onSelected(model),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ModelSearchPickerSheet extends StatelessWidget {
  final List<String> models;
  final String initialSelected;
  final ValueChanged<String> onSelected;
  final Future<List<String>> Function()? onReload;
  final bool Function(String) isMultimodalModel;
  final ModelPriceInfo? Function(String) getPriceForOption;
  final String? Function(ModelPriceInfo?) formatDropdownBadge;

  const _ModelSearchPickerSheet({
    required this.models,
    required this.initialSelected,
    required this.onSelected,
    this.onReload,
    required this.isMultimodalModel,
    required this.getPriceForOption,
    required this.formatDropdownBadge,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      child: SafeArea(
        top: false,
        child: _ModelSearchPickerContent(
          models: models,
          initialSelected: initialSelected,
          onSelected: onSelected,
          onReload: onReload,
          isMultimodalModel: isMultimodalModel,
          getPriceForOption: getPriceForOption,
          formatDropdownBadge: formatDropdownBadge,
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}

class _ModelSearchPickerDialog extends StatelessWidget {
  final List<String> models;
  final String initialSelected;
  final ValueChanged<String> onSelected;
  final Future<List<String>> Function()? onReload;
  final bool Function(String) isMultimodalModel;
  final ModelPriceInfo? Function(String) getPriceForOption;
  final String? Function(ModelPriceInfo?) formatDropdownBadge;

  const _ModelSearchPickerDialog({
    required this.models,
    required this.initialSelected,
    required this.onSelected,
    this.onReload,
    required this.isMultimodalModel,
    required this.getPriceForOption,
    required this.formatDropdownBadge,
  });

  @override
  Widget build(BuildContext context) {
    return _ModelSearchPickerContent(
      models: models,
      initialSelected: initialSelected,
      onSelected: onSelected,
      onReload: onReload,
      isMultimodalModel: isMultimodalModel,
      getPriceForOption: getPriceForOption,
      formatDropdownBadge: formatDropdownBadge,
      onClose: () => Navigator.of(context).pop(),
    );
  }
}

/// Reusable advanced settings widget matching layout of Image 2 & 3.
/// Renders Temperature, Max Tokens, Max Tool Output Size, Token Warning Threshold,
/// and hyperparameters (Top K, Top P, Repeat Penalty, Seed) with tooltips,
/// plus switches for Thinking capabilities and flags.
class LlmAdvancedSettingsForm extends StatelessWidget {
  final TextEditingController tempCtrl;
  final TextEditingController maxTokensCtrl;
  final TextEditingController maxToolOutputSizeCtrl;
  final TextEditingController tokenWarningThresholdCtrl;
  final TextEditingController topKCtrl;
  final TextEditingController topPCtrl;
  final TextEditingController repeatPenaltyCtrl;
  final TextEditingController seedCtrl;

  final bool thinking;
  final ValueChanged<bool> onThinkingChanged;
  final bool isSlm;
  final ValueChanged<bool> onIsSlmChanged;
  final bool isMultiModal;
  final ValueChanged<bool> onIsMultiModalChanged;
  final bool useNativeToolCall;
  final ValueChanged<bool> onUseNativeToolCallChanged;
  final bool useStreaming;
  final ValueChanged<bool> onUseStreamingChanged;
  final TextEditingController? maxToolCallsCtrl;
  final TextEditingController? turnLimitCtrl;
  final TextEditingController? timeoutSecondsCtrl;
  final TextEditingController? reasoningEffortCtrl;

  static const String _maxOutputTokensTooltip =
      'Maximum output (completion) tokens per LLM response.\n'
      '• OpenAI / OpenAI-compatible / DeepInfra / Mistral / Gemini / Ollama: '
      '0 uses the provider/model default (max_tokens is omitted, not capped at 4096).\n'
      '• Claude (Anthropic): API requires a positive value, so 0 falls back to 4096 '
      '(set e.g. 8192 or 16384 for longer responses).';

  const LlmAdvancedSettingsForm({
    super.key,
    required this.tempCtrl,
    required this.maxTokensCtrl,
    required this.maxToolOutputSizeCtrl,
    required this.tokenWarningThresholdCtrl,
    required this.topKCtrl,
    required this.topPCtrl,
    required this.repeatPenaltyCtrl,
    required this.seedCtrl,
    required this.thinking,
    required this.onThinkingChanged,
    required this.isSlm,
    required this.onIsSlmChanged,
    required this.isMultiModal,
    required this.onIsMultiModalChanged,
    required this.useNativeToolCall,
    required this.onUseNativeToolCallChanged,
    required this.useStreaming,
    required this.onUseStreamingChanged,
    this.maxToolCallsCtrl,
    this.turnLimitCtrl,
    this.timeoutSecondsCtrl,
    this.reasoningEffortCtrl,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: tempCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Temperature',
                  hintText: '0.0 - 2.0 (e.g. 0.2)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.thermostat_outlined),
                  isDense: true,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  final d = double.tryParse(v.trim());
                  if (d == null) return 'Invalid decimal';
                  if (d < 0.0 || d > 2.0) return 'Must be 0.0 - 2.0';
                  return null;
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Tooltip(
                message: _maxOutputTokensTooltip,
                waitDuration: const Duration(milliseconds: 350),
                child: TextFormField(
                  controller: maxTokensCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Global Max Output Tokens',
                    helperText: 'Per response (0 = provider default)',
                    suffixIcon: Tooltip(
                      message: _maxOutputTokensTooltip,
                      child: Icon(Icons.info_outline, size: 16),
                    ),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = int.tryParse(v.trim());
                    if (n == null || n < 0) return 'Must be >= 0';
                    return null;
                  },
                ),
              ),
            ),
          ],
        ),
        if (maxToolCallsCtrl != null || turnLimitCtrl != null)
          Row(
            children: [
              if (maxToolCallsCtrl != null)
                Expanded(
                  child: TextFormField(
                    controller: maxToolCallsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Max Tool Calls',
                      hintText: '30 (0 = unlimited)',
                      helperText: 'Per prompt turn (0 = unlimited)',
                      helperStyle: TextStyle(fontSize: 10, color: Colors.grey),
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.build_outlined),
                      isDense: true,
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = int.tryParse(v.trim());
                      if (n == null || n < 0) return 'Must be >= 0';
                      return null;
                    },
                  ),
                ),
              if (maxToolCallsCtrl != null && turnLimitCtrl != null)
                const SizedBox(width: 12),
              if (turnLimitCtrl != null)
                Expanded(
                  child: TextFormField(
                    controller: turnLimitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Turn Limit',
                      hintText: '0 = unlimited',
                      helperText: 'Max session turns (0 = unlimited)',
                      helperStyle: TextStyle(fontSize: 10, color: Colors.grey),
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.repeat),
                      isDense: true,
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = int.tryParse(v.trim());
                      if (n == null || n < 0) return 'Must be >= 0';
                      return null;
                    },
                  ),
                ),
            ],
          ),
        if (timeoutSecondsCtrl != null)
          TextFormField(
            controller: timeoutSecondsCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Request Timeout (sec)',
              hintText: '180 (3 min default)',
              helperText:
                  'HTTP / stream inactivity timeout in seconds (e.g. 120–600)',
              helperStyle: TextStyle(fontSize: 10, color: Colors.grey),
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.timer_outlined),
              isDense: true,
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return null;
              final n = int.tryParse(v.trim());
              if (n == null || n < 10) return 'Must be >= 10 seconds';
              return null;
            },
          ),
        TextFormField(
          controller: maxToolOutputSizeCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Max Tool Output Size (chars)',
            hintText: '0 = unlimited',
            helperText: 'Limit tool output size (0 = unlimited)',
            helperStyle: TextStyle(fontSize: 10, color: Colors.grey),
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.build_circle_outlined),
            isDense: true,
          ),
          validator: (v) {
            if (v == null || v.trim().isEmpty) return null;
            final n = int.tryParse(v.trim());
            if (n == null || n < 0) return 'Must be >= 0';
            return null;
          },
        ),
        TextFormField(
          controller: tokenWarningThresholdCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Token Warning Threshold',
            hintText: 'e.g. 1500000',
            helperText: 'Cleanup suggestion after this many tokens',
            helperStyle: TextStyle(fontSize: 10, color: Colors.grey),
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.warning_amber_outlined),
            isDense: true,
          ),
          validator: (v) {
            if (v == null || v.trim().isEmpty) return null;
            final n = int.tryParse(v.trim());
            if (n == null || n < 0) return 'Must be >= 0';
            return null;
          },
        ),
        Row(
          children: [
            Expanded(
              child: _field(
                label: 'Top K',
                tooltip:
                    'Limits vocabulary to the top-K tokens at each step. Lower = more deterministic. Range: 1–100.',
                hint: '40',
                controller: topKCtrl,
                isInt: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(
                label: 'Top P',
                tooltip:
                    'Nucleus sampling cutoff. Lower = more focused output. Range: 0.0–1.0.',
                hint: '0.9',
                controller: topPCtrl,
                isDecimal: true,
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _field(
                label: 'Repeat Penalty',
                tooltip:
                    'Penalizes repeating tokens. Values > 1.0 reduce repetition. Range: 0.5–2.0.',
                hint: '1.1',
                controller: repeatPenaltyCtrl,
                isDecimal: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(
                label: 'Seed',
                tooltip:
                    'Random seed for reproducible outputs. Leave empty for random.',
                hint: '42',
                controller: seedCtrl,
                isInt: true,
              ),
            ),
          ],
        ),
        const Divider(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Thinking / Reasoning capabilities',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          ),
          subtitle: const Text(
            'Allow the model to emit internal thinking/reasoning tokens (e.g. <think> blocks, QwQ, DeepSeek-R1). Disable to suppress thinking output and reduce token usage.',
            style: TextStyle(fontSize: 10, color: Colors.grey),
          ),
          value: thinking,
          onChanged: (v) => onThinkingChanged(v),
        ),
        if (reasoningEffortCtrl != null)
          TextFormField(
            controller: reasoningEffortCtrl,
            decoration: InputDecoration(
              labelText: 'Reasoning Effort',
              hintText: 'Default (auto) — e.g. low, medium, high, max',
              helperText:
                  'Select a preset or type a custom model-specific value (leave empty for model default)',
              helperStyle: const TextStyle(fontSize: 10, color: Colors.grey),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.psychology_outlined),
              isDense: true,
              suffixIcon: PopupMenuButton<String>(
                tooltip: 'Select reasoning effort preset',
                icon: const Icon(Icons.arrow_drop_down),
                onSelected: (value) {
                  reasoningEffortCtrl!.text = value == '__default__'
                      ? ''
                      : value;
                },
                itemBuilder: (_) => [
                  const PopupMenuItem<String>(
                    value: '__default__',
                    child: Text('Default (Auto)'),
                  ),
                  const PopupMenuDivider(),
                  ...LlmConfig.standardReasoningEfforts.map(
                    (level) =>
                        PopupMenuItem<String>(value: level, child: Text(level)),
                  ),
                ],
              ),
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Small Language Model (SLM)',
            style: TextStyle(fontSize: 12),
          ),
          subtitle: const Text(
            'Enforce short and simple warmup instructions',
            style: TextStyle(fontSize: 10, color: Colors.grey),
          ),
          value: isSlm,
          onChanged: (v) => onIsSlmChanged(v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Multi-modal features enabled',
            style: TextStyle(fontSize: 12),
          ),
          value: isMultiModal,
          onChanged: (v) => onIsMultiModalChanged(v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Native tool calls supported',
            style: TextStyle(fontSize: 12),
          ),
          value: useNativeToolCall,
          onChanged: (v) => onUseNativeToolCallChanged(v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Enable token streaming',
            style: TextStyle(fontSize: 12),
          ),
          subtitle: const Text(
            'Receive text increments token-by-token in real-time',
            style: TextStyle(fontSize: 10, color: Colors.grey),
          ),
          value: useStreaming,
          onChanged: (v) => onUseStreamingChanged(v),
        ),
      ],
    );
  }

  static Widget _field({
    required String label,
    required String tooltip,
    required TextEditingController controller,
    String? hint,
    bool isInt = false,
    bool isDecimal = false,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
        suffixIcon: Tooltip(
          message: tooltip,
          triggerMode: TooltipTriggerMode.tap,
          child: const Icon(Icons.info_outline, size: 16),
        ),
      ),
      keyboardType: isInt
          ? TextInputType.number
          : (isDecimal
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text),
      validator: (v) {
        if (v == null || v.trim().isEmpty) return null;
        if (isInt) {
          final n = int.tryParse(v.trim());
          if (n == null) return 'Invalid integer';
        }
        if (isDecimal) {
          final d = double.tryParse(v.trim());
          if (d == null) return 'Invalid decimal';
        }
        return null;
      },
    );
  }
}

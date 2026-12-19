import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';
import '../utils/platform_io/platform_io.dart';
import '../../playground_controller.dart';
import 'remote_mcp_dialog.dart';
import 'edit_mcp_dialog.dart';
import 'llm_profiles_tab.dart';
import 'mcp_server_registry_tab.dart';
import '../mcp_localizations.dart';
import '../services/embedded_llm/embedded_llm_driver.dart';
import '../models/system_prompt_template.dart';

class SettingsDrawer extends StatelessWidget {
  final PlaygroundController controller;
  final List<SystemPromptTemplate>? systemPromptTemplates;
  final bool? showSystemPromptTemplates;

  const SettingsDrawer({
    super.key,
    required this.controller,
    this.systemPromptTemplates,
    this.showSystemPromptTemplates,
  });

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SettingsPanel(
        controller: controller,
        systemPromptTemplates: systemPromptTemplates,
        showSystemPromptTemplates: showSystemPromptTemplates,
      ),
    );
  }
}

class SettingsPanel extends StatefulWidget {
  final PlaygroundController controller;
  final int initialTabIndex;
  final List<SystemPromptTemplate>? systemPromptTemplates;
  final bool? showSystemPromptTemplates;

  const SettingsPanel({
    super.key,
    required this.controller,
    this.initialTabIndex = 0,
    this.systemPromptTemplates,
    this.showSystemPromptTemplates,
  });

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late LlmProvider _selectedProvider;
  final _modelCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _baseUrlCtrl = TextEditingController();
  late final TextEditingController _systemPromptCtrl;
  late final TextEditingController _terminalShellCtrl;
  late bool _chatMode;

  // Per-provider field cache — preserves model/apiKey/baseUrl when switching providers
  final _tempCtrl = TextEditingController(text: '0.2');
  final _maxTokensCtrl = TextEditingController(text: '0');
  final _maxToolCallsCtrl = TextEditingController(text: '30');
  final _turnLimitCtrl = TextEditingController(text: '0');
  final _maxToolOutputSizeCtrl = TextEditingController(text: '2560000');
  final _tokenWarningThresholdCtrl = TextEditingController(text: '1500000');
  final _topKCtrl = TextEditingController();
  final _topPCtrl = TextEditingController();
  final _repeatPenaltyCtrl = TextEditingController();
  final _seedCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _systemPromptCtrl = TextEditingController(
      text: widget.controller.systemPrompt,
    );
    _terminalShellCtrl = TextEditingController(
      text: widget.controller.terminalShell,
    );
    _chatMode = widget.controller.chatMode;
    widget.controller.addListener(_onControllerChange);
    _loadLlmValues();
  }

  @override
  void didUpdateWidget(SettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChange);
      widget.controller.addListener(_onControllerChange);
      _loadLlmValues();
    }
  }

  void _onControllerChange() {
    if (mounted) {
      setState(() {
        _loadLlmValues();
      });
    }
  }

  void _loadLlmValues() {
    final config = widget.controller.llmConfig;
    var provider = config.provider;
    final isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);
    if (provider == LlmProvider.embedded && !EmbeddedLlmRegistry.isAvailable) {
      provider = LlmProvider.none;
    } else if (provider == LlmProvider.claudeCode && !isDesktop) {
      provider = LlmProvider.none;
    }
    _selectedProvider = provider;

    // Avoid resetting text cursor while user is typing in settings panel
    if (_modelCtrl.text != config.model) {
      _modelCtrl.text = config.model;
    }
    if (_apiKeyCtrl.text != config.apiKey) {
      _apiKeyCtrl.text = config.apiKey;
    }
    if (_baseUrlCtrl.text != config.baseUrl) {
      _baseUrlCtrl.text = config.baseUrl;
    }
    if (_tempCtrl.text != config.temperature.toString()) {
      _tempCtrl.text = config.temperature.toString();
    }
    if (_maxTokensCtrl.text != config.maxTokens.toString()) {
      _maxTokensCtrl.text = config.maxTokens.toString();
    }
    if (_maxToolCallsCtrl.text != widget.controller.maxToolCalls.toString()) {
      _maxToolCallsCtrl.text = widget.controller.maxToolCalls.toString();
    }
    if (_turnLimitCtrl.text != widget.controller.turnLimit.toString()) {
      _turnLimitCtrl.text = widget.controller.turnLimit.toString();
    }
    if (_maxToolOutputSizeCtrl.text != config.maxToolOutputSize.toString()) {
      _maxToolOutputSizeCtrl.text = config.maxToolOutputSize.toString();
    }
    if (_tokenWarningThresholdCtrl.text !=
        config.tokenWarningThreshold.toString()) {
      _tokenWarningThresholdCtrl.text = config.tokenWarningThreshold.toString();
    }
    if (_topKCtrl.text != (config.topK?.toString() ?? '')) {
      _topKCtrl.text = config.topK?.toString() ?? '';
    }
    if (_topPCtrl.text != (config.topP?.toString() ?? '')) {
      _topPCtrl.text = config.topP?.toString() ?? '';
    }
    if (_repeatPenaltyCtrl.text != (config.repeatPenalty?.toString() ?? '')) {
      _repeatPenaltyCtrl.text = config.repeatPenalty?.toString() ?? '';
    }
    if (_seedCtrl.text != (config.seed?.toString() ?? '')) {
      _seedCtrl.text = config.seed?.toString() ?? '';
    }

    if (_systemPromptCtrl.text != widget.controller.systemPrompt) {
      _systemPromptCtrl.text = widget.controller.systemPrompt;
    }
    if (_terminalShellCtrl.text != widget.controller.terminalShell) {
      _terminalShellCtrl.text = widget.controller.terminalShell;
    }
    _chatMode = widget.controller.chatMode;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChange);
    // Auto-save LLM configuration if modified and valid
    if (_selectedProvider != LlmProvider.none &&
        _modelCtrl.text.trim().isNotEmpty) {
      final current = widget.controller.llmConfig;
      if (current.provider != _selectedProvider ||
          current.model != _modelCtrl.text.trim() ||
          current.apiKey != _apiKeyCtrl.text.trim() ||
          current.baseUrl != _baseUrlCtrl.text.trim()) {
        final updated = current.copyWith(
          provider: _selectedProvider,
          model: _modelCtrl.text.trim(),
          apiKey: _apiKeyCtrl.text.trim(),
          baseUrl: _baseUrlCtrl.text.trim(),
        );
        widget.controller.updateLlmConfig(updated);
      }
    }
    _systemPromptCtrl.dispose();
    _terminalShellCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _tempCtrl.dispose();
    _maxTokensCtrl.dispose();
    _maxToolOutputSizeCtrl.dispose();
    _tokenWarningThresholdCtrl.dispose();
    _topKCtrl.dispose();
    _topPCtrl.dispose();
    _repeatPenaltyCtrl.dispose();
    _seedCtrl.dispose();
    _maxToolCallsCtrl.dispose();
    _turnLimitCtrl.dispose();
    super.dispose();
  }

  Future<void> _testMcpServerConnection(McpServerConfig server) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final tempClient = MCPClient(
        server.url,
        mcpEndpoint: server.mcpEndpoint,
        bearerToken: server.apiKey,
        apiPassword: server.apiPassword,
      );
      await tempClient.connect().timeout(const Duration(seconds: 10));
      final toolsCount = tempClient.availableTools.length;
      tempClient.dispose();

      // Update online status in controller
      await widget.controller.updateServer(server.copyWith(isOnline: true));

      if (!mounted) return;
      Navigator.pop(context); // close loading spinner
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Successfully connected to ${server.name}! ($toolsCount tools found)',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      // Update online status to false in controller
      await widget.controller.updateServer(server.copyWith(isOnline: false));

      if (!mounted) return;
      Navigator.pop(context); // close loading spinner
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to connect: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _discoverServerTools(McpServerConfig server) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final tempClient = MCPClient(
        server.url,
        mcpEndpoint: server.mcpEndpoint,
        bearerToken: server.apiKey,
        apiPassword: server.apiPassword,
      );
      await tempClient.connect().timeout(const Duration(seconds: 10));
      final tools = tempClient.availableTools;
      tempClient.dispose();

      if (!mounted) return;
      Navigator.pop(context); // close loader

      final isMobile = MediaQuery.sizeOf(context).width < 600;
      Widget buildToolsList() {
        return tools.isEmpty
            ? const Center(child: Text('No tools reported by this server.'))
            : ListView.builder(
                itemCount: tools.length,
                itemBuilder: (c, idx) {
                  final t = tools[idx];
                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ExpansionTile(
                      title: Text(
                        t.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        t.description ?? 'No description',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      childrenPadding: const EdgeInsets.all(12),
                      children: [
                        if (t.description != null) ...[
                          Text(
                            t.description!,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 6),
                        ],
                        const Text(
                          'Schema:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            const JsonEncoder.withIndent(
                              '  ',
                            ).convert(t.inputSchema ?? {}),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
      }

      showDialog(
        context: context,
        builder: (ctx) {
          if (isMobile) {
            return Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(
                  title: Text('Tools: ${server.name}'),
                  leading: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: buildToolsList(),
                  ),
                ),
              ),
            );
          }
          return AlertDialog(
            title: Text('Tools from ${server.name}'),
            content: SizedBox(width: 480, height: 450, child: buildToolsList()),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context); // close loader
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Failed to Fetch Tools'),
          content: Text(e.toString()),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = McpPlaygroundLocalizations.of(context);
    final isDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final tabCount = isDesktop ? 4 : 3;
    return DefaultTabController(
      initialIndex: widget.initialTabIndex.clamp(0, tabCount - 1),
      length: tabCount,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  children: [
                    const Icon(Icons.settings_outlined),
                    const SizedBox(width: 8),
                    Text(
                      l10n.get('playgroundSettings'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const Spacer(),
                    if (Navigator.of(context).canPop())
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                  ],
                ),
              ),
              TabBar(
                labelColor: theme.colorScheme.primary,
                unselectedLabelColor: Colors.grey,
                indicatorSize: TabBarIndicatorSize.tab,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  const Tab(
                    icon: Icon(Icons.smart_toy_outlined),
                    text: 'Agent & Tools',
                  ),
                  const Tab(
                    icon: Icon(Icons.psychology_outlined),
                    text: 'LLM Settings',
                  ),
                  const Tab(
                    icon: Icon(Icons.hub_outlined),
                    text: 'MCP Servers',
                  ),
                  if (isDesktop)
                    const Tab(
                      icon: Icon(Icons.app_registration_outlined),
                      text: 'Registry',
                    ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: TabBarView(
                  children: [
                    // Tab 0: Agent & Tools
                    _buildAgentAndToolsTab(theme),
                    // Tab 1: LLM Settings & Multi-Profiles
                    LlmProfilesTab(controller: widget.controller),
                    // Tab 2: MCP Servers
                    ListView(
                      padding: const EdgeInsets.all(16.0),
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'CONFIGURED MCP SERVERS',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add_link, size: 24),
                              tooltip: 'Add / Catalog MCP',
                              onPressed: () => RemoteMcpDialog.show(
                                context,
                                widget.controller,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (widget.controller.servers.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24.0),
                            child: Center(
                              child: Text(
                                'No HTTP MCP servers configured.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                          )
                        else
                          ...widget.controller.servers.map((server) {
                            final statusColor = server.isOnline == true
                                ? Colors.green
                                : (server.isOnline == false
                                      ? Colors.red
                                      : Colors.grey);
                            final statusLabel = server.isOnline == true
                                ? 'Online'
                                : (server.isOnline == false
                                      ? 'Offline'
                                      : 'Unknown');
                            final apiKeyStatus =
                                (server.apiKey ?? '').trim().isNotEmpty
                                ? 'API key configured'
                                : 'API key missing';

                            return Card(
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  16,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Tooltip(
                                          message:
                                              'Server Status: $statusLabel',
                                          child: Icon(
                                            Icons.circle,
                                            size: 10,
                                            color: statusColor,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Transform.scale(
                                          scale: 0.8,
                                          child: Switch(
                                            value: server.enabled,
                                            onChanged: (val) => widget
                                                .controller
                                                .toggleServer(server.id, val),
                                          ),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.list_alt,
                                            size: 20,
                                          ),
                                          tooltip: 'Discover Tools',
                                          onPressed: () =>
                                              _discoverServerTools(server),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 20,
                                          ),
                                          tooltip: 'Edit Server',
                                          onPressed: () =>
                                              EditMcpServerDialog.show(
                                                context,
                                                server,
                                                widget.controller,
                                              ),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.wifi_tethering,
                                            size: 20,
                                          ),
                                          tooltip: 'Test Connection',
                                          onPressed: () =>
                                              _testMcpServerConnection(server),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            color: Colors.red,
                                            size: 20,
                                          ),
                                          tooltip: 'Remove',
                                          onPressed: () => widget.controller
                                              .removeServer(server.id),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      server.name,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      [
                                        if (server.description != null &&
                                            server.description!
                                                .trim()
                                                .isNotEmpty)
                                          server.description!.trim(),
                                        '${server.url}${server.mcpEndpoint}',
                                        'Cloud MCP - $statusLabel',
                                        apiKeyStatus,
                                      ].join('\n'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: theme
                                            .colorScheme
                                            .onSurfaceVariant
                                            .withValues(alpha: 0.8),
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                    if (isDesktop)
                      McpServerRegistryTab(controller: widget.controller),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAgentAndToolsTab(ThemeData theme) {
    final localTools = widget.controller.localTools;
    final mcpTools = widget.controller.mcpManager.availableTools;
    final allAvailableNames = <String>{
      ...localTools.map((t) => t.name),
      ...mcpTools.map((t) => t.name),
    };
    final activeCount = widget.controller.enabledToolNames
        .where((name) => allAvailableNames.contains(name))
        .length;
    final totalTools = allAvailableNames.length;
    final hasConfiguredServers = widget.controller.servers.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        // Mode Selector Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _chatMode
                          ? Icons.chat_bubble_outline
                          : Icons.smart_toy_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Operation Mode',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          setState(() {
                            _chatMode = false;
                            widget.controller.chatMode = false;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 16,
                          ),
                          decoration: BoxDecoration(
                            color: !_chatMode
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: !_chatMode
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.outlineVariant.withValues(
                                      alpha: 0.4,
                                    ),
                              width: !_chatMode ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.smart_toy_outlined,
                                size: 18,
                                color: !_chatMode
                                    ? theme.colorScheme.onPrimaryContainer
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Agent Mode',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: !_chatMode
                                      ? theme.colorScheme.onPrimaryContainer
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          setState(() {
                            _chatMode = true;
                            widget.controller.chatMode = true;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 16,
                          ),
                          decoration: BoxDecoration(
                            color: _chatMode
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _chatMode
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.outlineVariant.withValues(
                                      alpha: 0.4,
                                    ),
                              width: _chatMode ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline,
                                size: 18,
                                color: _chatMode
                                    ? theme.colorScheme.onPrimaryContainer
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Direct Chat',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: _chatMode
                                      ? theme.colorScheme.onPrimaryContainer
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _chatMode
                      ? 'Direct LLM conversation without tools or system prompt (fastest for simple queries).'
                      : 'Equipped with autonomous tools, memory, and persona guidelines.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // System Prompt Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.edit_note, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'System Prompt / Persona',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_systemPromptCtrl.text.isNotEmpty)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.clear, size: 14),
                        label: const Text(
                          'Clear',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () {
                          setState(() {
                            _systemPromptCtrl.clear();
                            widget.controller.systemPrompt = '';
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _systemPromptCtrl,
                  maxLines: 5,
                  minLines: 3,
                  onChanged: (val) {
                    widget.controller.systemPrompt = val;
                  },
                  decoration: const InputDecoration(
                    hintText:
                        'Enter instructions, persona details, or operational guidelines for the agent...',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.all(12),
                  ),
                ),
                if ((widget.showSystemPromptTemplates ??
                        widget.controller.showSystemPromptTemplates) &&
                    (widget.systemPromptTemplates ??
                            widget.controller.systemPromptTemplates ??
                            kDefaultSystemPromptTemplates)
                        .isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Quick Persona Templates:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final tpl
                          in (widget.systemPromptTemplates ??
                              widget.controller.systemPromptTemplates ??
                              kDefaultSystemPromptTemplates))
                        ActionChip(
                          avatar: tpl.icon != null
                              ? Icon(tpl.icon, size: 14)
                              : null,
                          label: Text(
                            tpl.label,
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () {
                            setState(() {
                              _systemPromptCtrl.text = tpl.prompt;
                              widget.controller.systemPrompt = tpl.prompt;
                            });
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        // Coding & Terminal Shell Card (desktop/native platforms)
        if (!kIsWeb) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.terminal,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Coding & Terminal Shell',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _terminalShellCtrl,
                    onChanged: (val) {
                      if (val.trim().isNotEmpty) {
                        widget.controller.updateTerminalShell(val);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Terminal Shell (terminal_exec)',
                      hintText: TerminalExecTool.defaultShellForPlatform(
                        operatingSystem: platformOperatingSystem,
                      ),
                      helperText:
                          'Select a preset or type a custom shell executable path',
                      helperStyle: const TextStyle(
                        fontSize: 10,
                        color: Colors.grey,
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: PopupMenuButton<String>(
                        tooltip: 'Select shell preset',
                        icon: const Icon(Icons.arrow_drop_down),
                        onSelected: (value) {
                          _terminalShellCtrl.text = value;
                          widget.controller.updateTerminalShell(value);
                        },
                        itemBuilder: (_) => [
                          for (final preset
                              in TerminalExecTool.shellPresetsForPlatform(
                                operatingSystem: platformOperatingSystem,
                              ))
                            PopupMenuItem<String>(
                              value: preset,
                              child: Text(preset),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        // Tools Selection Card (hidden in Direct Chat mode)
        if (!_chatMode) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.handyman_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tools ($activeCount / $totalTools Active)',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (totalTools > 0) ...[
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            final allNames = <String>{
                              ...localTools.map((t) => t.name),
                              ...mcpTools.map((t) => t.name),
                            };
                            setState(() {
                              widget.controller.updateEnabledTools(allNames);
                            });
                          },
                          child: const Text(
                            'Enable All',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 4),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            setState(() {
                              widget.controller.updateEnabledTools({});
                            });
                          },
                          child: const Text(
                            'Disable All',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_chatMode) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Text(
                        'Tools are bypassed while Direct Chat Mode is active.',
                        style: TextStyle(
                          color: Colors.orange.shade700,
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (totalTools == 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16.0),
                      child: Center(
                        child: Text(
                          hasConfiguredServers
                              ? 'No tools discovered yet. Make sure configured MCP servers are enabled and connected in the MCP Servers tab.'
                              : 'No local or remote tools registered yet. Connect remote MCP servers in the MCP Servers tab to equip the agent.',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else ...[
                    if (localTools.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0, bottom: 4.0),
                        child: Text(
                          'Local Tools (${localTools.length})',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      for (final tool in localTools) ...[
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  tool.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (tool is GenerateImageTool)
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.tune, size: 14),
                                  label: Text(
                                    widget.controller.imageGenConfig.displayLabel,
                                    style: const TextStyle(fontSize: 11),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onPressed: () => _showImageGenConfigDialog(context),
                                ),
                            ],
                          ),
                          subtitle: Text(
                            tool.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          value: widget.controller.enabledToolNames.contains(
                            tool.name,
                          ),
                          onChanged: (val) {
                            setState(() {
                              widget.controller.toggleToolEnabled(
                                tool.name,
                                val ?? false,
                              );
                            });
                          },
                        ),
                      ],
                    ],
                    if (mcpTools.isNotEmpty) ...[
                      const Divider(height: 20),
                      Padding(
                        padding: const EdgeInsets.only(top: 4.0, bottom: 4.0),
                        child: Text(
                          'MCP Server Tools (${mcpTools.length})',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.secondary,
                          ),
                        ),
                      ),
                      for (final tool in mcpTools)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tool.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          subtitle: tool.description != null
                              ? Text(
                                  tool.description!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                )
                              : null,
                          value: widget.controller.enabledToolNames.contains(
                            tool.name,
                          ),
                          onChanged: (val) {
                            setState(() {
                              widget.controller.toggleToolEnabled(
                                tool.name,
                                val ?? false,
                              );
                            });
                          },
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () {
            widget.controller.systemPrompt = _systemPromptCtrl.text.trim();
            widget.controller.chatMode = _chatMode;
            if (!kIsWeb && _terminalShellCtrl.text.trim().isNotEmpty) {
              widget.controller.updateTerminalShell(_terminalShellCtrl.text);
            }
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Agent settings applied.')),
            );
          },
          icon: const Icon(Icons.check),
          label: const Text('Save & Apply Agent Settings'),
        ),
      ],
    );
  }

  Future<void> _showImageGenConfigDialog(BuildContext context) async {
    final current = widget.controller.imageGenConfig;
    var preset = current.preset;
    var provider = current.provider;
    final modelCtrl = TextEditingController(text: current.model);
    final baseUrlCtrl = TextEditingController(text: current.baseUrl);
    final apiKeyCtrl = TextEditingController(text: current.apiKey);
    var obscureKey = true;

    void applyPreset(String newPreset) {
      preset = newPreset;
      if (newPreset == 'deepinfra_flux') {
        final p = ImageGenConfig.deepInfraFlux(apiKey: apiKeyCtrl.text);
        provider = p.provider;
        modelCtrl.text = p.model;
        baseUrlCtrl.text = p.baseUrl;
      } else if (newPreset == 'gemini_nano_banana') {
        final p = ImageGenConfig.geminiNanoBanana(apiKey: apiKeyCtrl.text);
        provider = p.provider;
        modelCtrl.text = p.model;
        baseUrlCtrl.text = p.baseUrl;
      } else if (newPreset == 'openai_gpt_image') {
        final p = ImageGenConfig.openAiGptImage(apiKey: apiKeyCtrl.text);
        provider = p.provider;
        modelCtrl.text = p.model;
        baseUrlCtrl.text = p.baseUrl;
      } else if (newPreset == 'custom') {
        if (provider == LlmProvider.none) {
          provider = LlmProvider.openaiCompatible;
        }
      } else {
        provider = LlmProvider.none;
        modelCtrl.clear();
        baseUrlCtrl.clear();
      }
    }

    final saved = await showDialog<ImageGenConfig>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isAuto = preset == 'auto';
          final isCustom = preset == 'custom';
          final needsBaseUrl = !isAuto && provider != LlmProvider.gemini;

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.image_outlined, size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Image Generator Settings',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: preset,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Image Generator Model',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'auto',
                          child: Text('Auto (Active / Saved LLM)'),
                        ),
                        DropdownMenuItem(
                          value: 'deepinfra_flux',
                          child: Text('Black Forest Labs — FLUX-1-schnell (DeepInfra)'),
                        ),
                        DropdownMenuItem(
                          value: 'gemini_nano_banana',
                          child: Text('Google Gemini — Nano Banana (gemini-2.5-flash-image)'),
                        ),
                        DropdownMenuItem(
                          value: 'openai_gpt_image',
                          child: Text('OpenAI — GPT Image 1 (gpt-image-1)'),
                        ),
                        DropdownMenuItem(
                          value: 'custom',
                          child: Text('Custom Model / Endpoint'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => applyPreset(val));
                        }
                      },
                    ),
                    if (!isAuto) ...[
                      const SizedBox(height: 12),
                      if (isCustom) ...[
                        DropdownButtonFormField<LlmProvider>(
                          initialValue: provider == LlmProvider.gemini
                              ? LlmProvider.gemini
                              : LlmProvider.openaiCompatible,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'API Protocol',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: LlmProvider.openaiCompatible,
                              child: Text('OpenAI-Compatible (/images/generations)'),
                            ),
                            DropdownMenuItem(
                              value: LlmProvider.gemini,
                              child: Text('Google Gemini (generateContent IMAGE)'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => provider = val);
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: modelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Model ID',
                          hintText: 'e.g. black-forest-labs/FLUX-1-schnell',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      if (needsBaseUrl) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: baseUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Base Endpoint URL',
                            hintText: 'https://api.deepinfra.com/v1/openai',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: apiKeyCtrl,
                        obscureText: obscureKey,
                        decoration: InputDecoration(
                          labelText: 'API Key (optional)',
                          helperText: 'Leave blank to reuse key from LLM Settings',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureKey ? Icons.visibility : Icons.visibility_off,
                              size: 18,
                            ),
                            onPressed: () =>
                                setDialogState(() => obscureKey = !obscureKey),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop(
                    ImageGenConfig(
                      preset: preset,
                      provider: provider,
                      baseUrl: baseUrlCtrl.text.trim(),
                      model: modelCtrl.text.trim(),
                      apiKey: apiKeyCtrl.text.trim(),
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );

    modelCtrl.dispose();
    baseUrlCtrl.dispose();
    apiKeyCtrl.dispose();

    if (saved != null) {
      await widget.controller.updateImageGenConfig(saved);
      if (mounted) {
        setState(() {});
      }
    }
  }
}

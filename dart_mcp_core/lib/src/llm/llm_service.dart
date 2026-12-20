import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:googleai_dart/googleai_dart.dart' as gemini;
import 'package:openai_dart/openai_dart.dart' as openai;
import 'package:anthropic_sdk_dart/anthropic_sdk_dart.dart' as anthropic;
import 'package:ollama_dart/ollama_dart.dart' as ollama;
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../auth/auth.dart';
import '../claude_code/claude_code_service.dart';
import '../models/models.dart';
import 'llm_response.dart';

const _uuid = Uuid();

/// Service provider class wrapping client integrations for various LLM SDKs.
class LLMService {
  static final Map<String, dynamic> _clientCache = {};

  /// Pluggable delegate to handle embedded (on-device) models execution.
  static Future<LLMResponse> Function({
    required LlmConfig config,
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  })?
  embeddedHandler;

  /// Pluggable delegate to handle streaming embedded (on-device) models execution.
  static Stream<LLMStreamChunk> Function({
    required LlmConfig config,
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  })?
  embeddedStreamHandler;

  /// Optional override delegate for non-streaming `LlmProvider.claudeCode` execution.
  static Future<LLMResponse> Function({
    required LlmConfig config,
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  })?
  claudeCodeHandler;

  /// Optional override delegate for streaming `LlmProvider.claudeCode` execution.
  static Stream<LLMStreamChunk> Function({
    required LlmConfig config,
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  })?
  claudeCodeStreamHandler;

  static final List<void Function(ClaudeCodeEvent)> _claudeCodeEventListeners =
      [];

  /// Registers a listener to receive live [ClaudeCodeEvent] telemetry (such as
  /// rate limits, active model, and token usage) emitted while [LLMService]
  /// runs `LlmProvider.claudeCode` completions.
  static void addClaudeCodeEventListener(
    void Function(ClaudeCodeEvent) listener,
  ) {
    if (!_claudeCodeEventListeners.contains(listener)) {
      _claudeCodeEventListeners.add(listener);
    }
  }

  /// Removes a previously registered [ClaudeCodeEvent] listener.
  static void removeClaudeCodeEventListener(
    void Function(ClaudeCodeEvent) listener,
  ) {
    _claudeCodeEventListeners.remove(listener);
  }

  /// Dispatches a [ClaudeCodeEvent] to all registered listeners without letting
  /// listener failures interrupt active generation streams.
  static void dispatchClaudeCodeEvent(ClaudeCodeEvent event) {
    final snapshot = List<void Function(ClaudeCodeEvent)>.of(
      _claudeCodeEventListeners,
    );
    for (final listener in snapshot) {
      try {
        listener(event);
      } catch (_) {}
    }
  }

  /// Optional factory for creating underlying [http.Client] instances used by
  /// LLM adapters (e.g. to route Flutter Web requests through a same-origin
  /// proxy or attach custom transport behavior).
  ///
  /// When `null`, a standard [http.Client] is created.
  static http.Client Function()? httpClientFactory;

  /// Pluggable [OAuthService] used to resolve and refresh OAuth SSO tokens
  /// when [LlmConfig.authMethod] is not [AuthMethod.apiKey].
  static OAuthService? oauthService;

  static OAuthService _effectiveOAuthService() =>
      oauthService ?? OAuthService(client: _createHttpClient());

  static OAuthProviderConfig? _resolveOAuthProvider(LlmConfig config) {
    if (config.authMethod == AuthMethod.apiKey) return null;
    return config.resolvedOAuthProviderConfig;
  }

  static Future<String?> _resolveOAuthBearerToken(LlmConfig config) async {
    final oauthProvider = _resolveOAuthProvider(config);
    if (oauthProvider == null) return null;
    return await _effectiveOAuthService().validAccessToken(oauthProvider);
  }

  /// Base delay before retrying transient Gemini HTTP 503/429 responses.
  /// Can be overridden (e.g. `Duration.zero`) in unit tests.
  static Duration geminiTransientRetryDelay = const Duration(seconds: 1);

  static http.Client _createHttpClient() =>
      httpClientFactory?.call() ?? http.Client();

  /// Wraps [inner] with the OpenAI-compatible request/response patch client
  /// (strips CORS-unfriendly headers such as `X-Request-ID`, normalizes
  /// messages/tool calls, and enforces request timeouts). Visible for testing.
  static http.Client wrapOpenAiCompatibleHttpClient(
    http.Client inner, {
    Duration timeout = const Duration(seconds: 180),
    bool isMistral = false,
    bool disableThinking = false,
  }) => _OpenAiCompatiblePatchClient(
    inner,
    timeout: timeout,
    isMistral: isMistral,
    disableThinking: disableThinking,
  );

  static T _getOrCreateClient<T>({
    required String key,
    required T Function() create,
  }) {
    if (_clientCache.containsKey(key)) {
      return _clientCache[key] as T;
    }
    final client = create();
    _clientCache[key] = client;
    return client;
  }

  /// Clears cached LLM clients and closes underlying HTTP clients so subsequent
  /// calls establish fresh TCP connections.
  static void clearCache() {
    for (final client in _clientCache.values) {
      try {
        (client as dynamic).close();
      } catch (_) {}
    }
    _clientCache.clear();
  }

  /// Generates a shared/cached [anthropic.AnthropicClient] configured with
  /// normalized base URL (`https://api.anthropic.com` without trailing `/v1`),
  /// API-key authentication (`x-api-key`), and legacy API version (`2023-06-01`)
  /// so sampling parameters remain supported across Claude models.
  static anthropic.AnthropicClient _getAnthropicClient(LlmConfig config) {
    final baseUrl = _normalizeAnthropicBaseUrl(config.baseUrl);
    final apiKey = config.apiKey.trim();
    final oauthProvider = _resolveOAuthProvider(config);
    final authCachePart =
        '${config.authMethod.configKey}_${oauthProvider?.id ?? ''}';
    final cacheKey =
        'anthropic_${apiKey}_${baseUrl}_${config.timeout.inSeconds}_$authCachePart';
    return _getOrCreateClient(
      key: cacheKey,
      create: () {
        final anthropic.AuthProvider authProvider = oauthProvider != null
            ? _OAuthAnthropicAuthProvider(
                providerConfig: oauthProvider,
                serviceResolver: _effectiveOAuthService,
                fallbackApiKey: apiKey,
              )
            : anthropic.ApiKeyProvider(apiKey);
        return anthropic.AnthropicClient(
          config: anthropic.AnthropicConfig(
            baseUrl: baseUrl,
            authProvider: authProvider,
            apiVersion: anthropic.AnthropicConfig.legacyApiVersion,
            defaultHeaders: const {
              'anthropic-dangerous-direct-browser-access': 'true',
            },
            timeout: config.timeout,
          ),
          httpClient: httpClientFactory?.call(),
        );
      },
    );
  }

  static String _normalizeAnthropicBaseUrl(String rawBaseUrl) {
    var base = rawBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      return 'https://api.anthropic.com';
    }
    if (base.toLowerCase().endsWith('/v1')) {
      base = base.substring(0, base.length - 3);
    }
    return base.isEmpty ? 'https://api.anthropic.com' : base;
  }

  static bool _anthropicDeprecatesSampling(String model) {
    final lower = model.trim().toLowerCase();
    final match = RegExp(
      r'claude-(?:(?:opus|sonnet|haiku)-)?(\d{1,2})(?:[-.](\d{1,2})(?=$|[-._]))?(?=$|[-._])',
    ).firstMatch(lower);
    if (match == null) return false;
    final major = int.tryParse(match.group(1) ?? '') ?? 0;
    final minor = int.tryParse(match.group(2) ?? '') ?? 0;
    return major >= 5 || (major == 4 && minor >= 7);
  }

  static bool _isAnthropicSamplingDeprecatedError(Object error) {
    if (error is anthropic.ApiException && error.statusCode == 400) {
      final msg = error.message.toLowerCase();
      return msg.contains('temperature') ||
          msg.contains('top_p') ||
          msg.contains('top_k');
    }
    return false;
  }

  static bool _isOpenAiReasoningModel(String model) {
    var normalized = model.trim().toLowerCase();
    if (normalized.startsWith('openai/')) {
      normalized = normalized.substring(7);
    }
    return RegExp(r'^(o1|o3|o4|gpt-5)($|[-._])').hasMatch(normalized);
  }

  static String _normalizeOpenAiBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return 'https://api.openai.com/v1';
    if (trimmed.toLowerCase() == 'https://api.openai.com') {
      return 'https://api.openai.com/v1';
    }
    return trimmed;
  }

  static String _normalizeGeminiBaseUrl(String raw) {
    var trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      return 'https://generativelanguage.googleapis.com';
    }
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('/v1beta')) {
      trimmed = trimmed.substring(0, trimmed.length - 7);
    } else if (lower.endsWith('/v1')) {
      trimmed = trimmed.substring(0, trimmed.length - 3);
    }
    return trimmed.isEmpty
        ? 'https://generativelanguage.googleapis.com'
        : trimmed;
  }

  static String _normalizeGeminiModel(String raw) {
    var model = raw.trim();
    if (model.isEmpty) return 'gemini-2.5-flash';
    if (model.startsWith('models/')) {
      model = model.substring(7);
    }
    return model.isEmpty ? 'gemini-2.5-flash' : model;
  }

  static bool _isGemini3OrNewer(String model) {
    final normalized = _normalizeGeminiModel(model).toLowerCase();
    return RegExp(r'^gemini-([3-9]|[1-9]\d)($|[-._])').hasMatch(normalized);
  }

  static gemini.ApiVersion _resolveGeminiApiVersion(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '').toLowerCase();
    if (trimmed.endsWith('/v1')) {
      return gemini.ApiVersion.v1;
    }
    return gemini.ApiVersion.v1beta;
  }

  static gemini.GoogleAIClient _getGeminiClient(LlmConfig config) {
    final baseUrl = _normalizeGeminiBaseUrl(config.baseUrl);
    final apiVersion = _resolveGeminiApiVersion(config.baseUrl);
    final apiKey = config.apiKey.trim();
    final oauthProvider = _resolveOAuthProvider(config);
    final authCachePart =
        '${config.authMethod.configKey}_${oauthProvider?.id ?? ''}';
    final cacheKey =
        'gemini_${apiKey}_${baseUrl}_${apiVersion.value}_${config.timeout.inSeconds}_$authCachePart';
    return _getOrCreateClient(
      key: cacheKey,
      create: () {
        final gemini.AuthProvider authProvider = oauthProvider != null
            ? _OAuthGeminiAuthProvider(
                providerConfig: oauthProvider,
                serviceResolver: _effectiveOAuthService,
                fallbackApiKey: apiKey,
              )
            : gemini.ApiKeyProvider(
                apiKey,
                placement: gemini.AuthPlacement.header,
              );
        return gemini.GoogleAIClient(
          config: gemini.GoogleAIConfig(
            baseUrl: baseUrl,
            apiMode: gemini.ApiMode.googleAI,
            apiVersion: apiVersion,
            authProvider: authProvider,
            timeout: config.timeout,
          ),
          httpClient: httpClientFactory?.call(),
        );
      },
    );
  }

  /// Fetches available model IDs from the configured LLM provider endpoint.
  ///
  /// Uses provider-appropriate authentication and required headers (for example
  /// `x-api-key` + `anthropic-version: 2023-06-01` for Anthropic Claude,
  /// `x-goog-api-key` for Gemini, or `Authorization: Bearer` for OpenAI/Mistral).
  static Future<List<String>> fetchModels(LlmConfig config) async {
    final provider = config.provider;
    final apiKey = config.apiKey.trim();
    final baseUrl = config.baseUrl.trim();
    final client = _createHttpClient();
    const requestTimeout = Duration(seconds: 10);

    try {
      if (provider == LlmProvider.claudeCode) {
        if (ClaudeCodeService.isSupportedOnCurrentPlatform) {
          final svc = ClaudeCodeService(
            initialConfig: ClaudeCodeConfig.fromLlmConfig(config),
          );
          try {
            await svc.probeCli(
              customPath: config.claudeCliPath.trim().isNotEmpty
                  ? config.claudeCliPath.trim()
                  : null,
            );
            final discovered = svc.models
                .map((m) => m.model.trim())
                .where((v) => v.isNotEmpty)
                .toList();
            if (discovered.isNotEmpty) return discovered;
          } finally {
            await svc.dispose();
          }
        }
        return kFallbackClaudeModels.map((m) => m.model).toList();
      }

      final oauthToken = await _resolveOAuthBearerToken(config);
      if (provider == LlmProvider.ollama) {
        final base = (baseUrl.isEmpty ? 'http://localhost:11434' : baseUrl)
            .replaceAll(RegExp(r'/+$'), '');
        final tagsBase = base.endsWith('/api') ? base : '$base/api';
        final url = Uri.parse('$tagsBase/tags');
        final headers = <String, String>{
          'Accept': 'application/json',
          if (oauthToken != null && oauthToken.isNotEmpty)
            'Authorization': 'Bearer $oauthToken'
          else if (apiKey.isNotEmpty)
            'Authorization': 'Bearer $apiKey',
        };
        final resp = await client
            .get(url, headers: headers)
            .timeout(requestTimeout);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return (data['models'] as List<dynamic>? ?? [])
            .map((m) => (m as Map<String, dynamic>)['name'] as String? ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
      }

      if (provider == LlmProvider.claude) {
        final base = _normalizeAnthropicBaseUrl(baseUrl);
        final url = Uri.parse('$base/v1/models?limit=100');
        final headers = <String, String>{
          'Accept': 'application/json',
          'anthropic-version': anthropic.AnthropicConfig.legacyApiVersion,
          'anthropic-dangerous-direct-browser-access': 'true',
          if (oauthToken != null && oauthToken.isNotEmpty) ...{
            'Authorization': 'Bearer $oauthToken',
            'anthropic-beta': 'oauth-2025-04-20',
          } else if (apiKey.isNotEmpty)
            'x-api-key': apiKey,
        };
        final resp = await client
            .get(url, headers: headers)
            .timeout(requestTimeout);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return (data['data'] as List<dynamic>? ?? [])
            .map((m) => (m as Map<String, dynamic>)['id'] as String? ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
      }

      if (provider == LlmProvider.gemini) {
        final base = _normalizeGeminiBaseUrl(baseUrl);
        final apiVersion = _resolveGeminiApiVersion(baseUrl);
        final url = Uri.parse('$base/${apiVersion.value}/models');
        final headers = <String, String>{
          'Accept': 'application/json',
          if (oauthToken != null && oauthToken.isNotEmpty)
            'Authorization': 'Bearer $oauthToken'
          else if (apiKey.isNotEmpty)
            'x-goog-api-key': apiKey,
        };
        final resp = await client
            .get(url, headers: headers)
            .timeout(requestTimeout);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return (data['models'] as List<dynamic>? ?? [])
            .map((m) {
              final raw = (m as Map<String, dynamic>)['name'] as String? ?? '';
              return raw.startsWith('models/') ? raw.substring(7) : raw;
            })
            .where((n) => n.isNotEmpty)
            .toList();
      }

      var resolvedBaseUrl = baseUrl;
      if (provider == LlmProvider.openai) {
        resolvedBaseUrl = _normalizeOpenAiBaseUrl(baseUrl);
      } else if (resolvedBaseUrl.isEmpty && provider == LlmProvider.mistral) {
        resolvedBaseUrl = 'https://api.mistral.ai/v1';
      }
      if (resolvedBaseUrl.isEmpty) {
        return const [];
      }

      final base = resolvedBaseUrl.replaceAll(RegExp(r'/+$'), '');
      final url = Uri.parse('$base/models');
      final headers = <String, String>{
        'Accept': 'application/json',
        if (oauthToken != null && oauthToken.isNotEmpty)
          'Authorization': 'Bearer $oauthToken'
        else if (apiKey.isNotEmpty)
          'Authorization': 'Bearer $apiKey',
      };
      final resp = await client
          .get(url, headers: headers)
          .timeout(requestTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      return (data['data'] as List<dynamic>? ?? [])
          .map((m) => (m as Map<String, dynamic>)['id'] as String? ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
    } finally {
      client.close();
    }
  }

  /// Generate completion using direct SDK adapters.
  static Future<LLMResponse> generate({
    required LlmConfig config,
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  }) async {
    switch (config.provider) {
      case LlmProvider.openai:
      case LlmProvider.openaiCompatible:
        return await _generateOpenAI(config, messages, tools, systemPrompt);
      case LlmProvider.mistral:
        return await _generateMistral(config, messages, tools, systemPrompt);
      case LlmProvider.claude:
        return await _generateAnthropic(config, messages, tools, systemPrompt);
      case LlmProvider.claudeCode:
        final handler = claudeCodeHandler;
        if (handler != null) {
          return await handler(
            config: config,
            messages: messages,
            tools: tools,
            systemPrompt: systemPrompt,
          );
        }
        final buffer = StringBuffer();
        LLMResponse? finalResp;
        await for (final chunk in generateStream(
          config: config,
          messages: messages,
          tools: tools,
          systemPrompt: systemPrompt,
        )) {
          if (chunk.textDelta.isNotEmpty) buffer.write(chunk.textDelta);
          if (chunk.isDone && chunk.finalResponse != null) {
            finalResp = chunk.finalResponse;
          }
        }
        return finalResp ?? LLMResponse(text: buffer.toString());
      case LlmProvider.gemini:
        return await _generateGemini(config, messages, tools, systemPrompt);
      case LlmProvider.ollama:
        return await _generateOllama(config, messages, tools, systemPrompt);
      case LlmProvider.embedded:
        final handler = embeddedHandler;
        if (handler == null) {
          throw Exception(
            'Embedded model handler not registered on LLMService.',
          );
        }
        return await handler(
          config: config,
          messages: messages,
          tools: tools,
          systemPrompt: systemPrompt,
        );
      default:
        throw Exception(
          'LLM provider not configured or unsupported: ${config.provider}',
        );
    }
  }

  /// Generate completion stream using direct SDK adapters.
  static Stream<LLMStreamChunk> generateStream({
    required LlmConfig config,
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  }) async* {
    switch (config.provider) {
      case LlmProvider.openai:
      case LlmProvider.openaiCompatible:
        yield* _streamOpenAI(config, messages, tools, systemPrompt);
      case LlmProvider.mistral:
        yield* _streamMistral(config, messages, tools, systemPrompt);
      case LlmProvider.claude:
        yield* _streamAnthropic(config, messages, tools, systemPrompt);
      case LlmProvider.claudeCode:
        final streamHandler = claudeCodeStreamHandler;
        if (streamHandler != null) {
          yield* streamHandler(
            config: config,
            messages: messages,
            tools: tools,
            systemPrompt: systemPrompt,
          );
        } else {
          yield* _streamClaudeCode(config, messages, tools, systemPrompt);
        }
      case LlmProvider.gemini:
        yield* _streamGemini(config, messages, tools, systemPrompt);
      case LlmProvider.ollama:
        yield* _streamOllama(config, messages, tools, systemPrompt);
      case LlmProvider.embedded:
        final streamHandler = embeddedStreamHandler;
        if (streamHandler == null) {
          throw Exception(
            'Embedded model stream handler not registered on LLMService.',
          );
        }
        yield* streamHandler(
          config: config,
          messages: messages,
          tools: tools,
          systemPrompt: systemPrompt,
        );
      default:
        throw Exception(
          'LLM provider not configured or unsupported for streaming: ${config.provider}',
        );
    }
  }

  /// Formats [systemPrompt], [messages], and [tools] into a single-turn payload
  /// suitable for [ClaudeCodeService.runCompletionStream]. Visible for testing.
  static ({
    String? systemPrompt,
    String prompt,
    List<({String mimeType, String base64Data})> images,
  })
  buildClaudeCodeCompletionInput({
    required List<ChatMessage> messages,
    required List<MCPTool> tools,
    String? systemPrompt,
  }) {
    final sysBuffer = StringBuffer();
    final trimmedSys = systemPrompt?.trim() ?? '';
    if (trimmedSys.isNotEmpty) {
      sysBuffer.writeln(trimmedSys);
    }

    final nonSystem = <ChatMessage>[];
    for (final msg in messages) {
      if (msg.role == ChatRole.system) {
        final content = msg.content.trim();
        if (content.isNotEmpty) {
          if (sysBuffer.isNotEmpty) sysBuffer.writeln();
          sysBuffer.writeln(content);
        }
      } else {
        nonSystem.add(msg);
      }
    }

    if (tools.isNotEmpty) {
      if (sysBuffer.isNotEmpty) sysBuffer.writeln();
      sysBuffer.writeln(
        '### Available Host Tools\n'
        'Built-in CLI tools are disabled in this session. When you need to call '
        'one of the host tools below, emit one or more blocks in this exact format '
        'and wait for the tool result:\n'
        '<tool_call>\n'
        '{"name": "<tool_name>", "arguments": {...}}\n'
        '</tool_call>\n'
        'Only use tool names listed below:\n',
      );
      for (final tool in sortToolsDeterministically(tools)) {
        sysBuffer.writeln('- ${tool.name}: ${tool.description}');
        sysBuffer.writeln(
          '  Input schema: ${jsonEncode(sanitizeSchemaForLlm(tool.inputSchema))}',
        );
      }
    }

    final images = <({String mimeType, String base64Data})>[];
    String extractMessageText(ChatMessage msg) {
      final partsBuf = StringBuffer();
      if (msg.content.trim().isNotEmpty) {
        partsBuf.write(msg.content);
      }
      final atts = msg.attachments;
      if (atts != null) {
        for (final att in atts) {
          final bytes = att.bytes;
          if (bytes != null &&
              bytes.isNotEmpty &&
              att.mimeType.toLowerCase().startsWith('image/')) {
            images.add((
              mimeType: att.mimeType,
              base64Data: base64Encode(bytes),
            ));
          }
        }
      }
      final parts = msg.parts;
      if (parts != null) {
        for (final part in parts) {
          if (part is ImagePart) {
            final b64 = (part.base64 != null && part.base64!.trim().isNotEmpty)
                ? part.base64!.trim()
                : (part.bytes != null && part.bytes!.isNotEmpty
                    ? base64Encode(part.bytes!)
                    : '');
            if (b64.isNotEmpty) {
              images.add((mimeType: part.mimeType, base64Data: b64));
            }
          } else if (part is DocumentPart) {
            final docText = part.textContent?.trim() ?? '';
            if (docText.isNotEmpty) {
              if (partsBuf.isNotEmpty) partsBuf.write('\n\n');
              partsBuf.write('[Attached File: ${part.fileName}]\n$docText');
            }
          }
        }
      }
      return partsBuf.toString();
    }

    final String prompt;
    if (nonSystem.length == 1 && nonSystem.first.role == ChatRole.user) {
      prompt = extractMessageText(nonSystem.first);
    } else {
      final transcript = StringBuffer();
      for (final msg in nonSystem) {
        if (transcript.isNotEmpty) transcript.writeln('\n');
        switch (msg.role) {
          case ChatRole.user:
            transcript.write('User:\n${extractMessageText(msg)}');
          case ChatRole.assistant:
            if (msg.type == MessageType.toolCall && msg.toolName != null) {
              final callJson = jsonEncode({
                'name': msg.toolName,
                'arguments': msg.toolArguments ?? const <String, dynamic>{},
              });
              transcript.write(
                'Assistant:\n<tool_call>\n$callJson\n</tool_call>',
              );
            } else {
              transcript.write('Assistant:\n${extractMessageText(msg)}');
            }
          case ChatRole.tool:
            final name = (msg.toolName ?? 'tool').trim();
            transcript.write('Tool Result ($name):\n${msg.content}');
          case ChatRole.system:
            break;
        }
      }
      prompt = transcript.toString();
    }

    final finalSys = sysBuffer.toString().trim();
    return (
      systemPrompt: finalSys.isNotEmpty ? finalSys : null,
      prompt: prompt,
      images: images,
    );
  }

  static Stream<LLMStreamChunk> _streamClaudeCode(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async* {
    final input = buildClaudeCodeCompletionInput(
      messages: messages,
      tools: tools,
      systemPrompt: systemPrompt,
    );
    final textBuffer = StringBuffer();
    bool sawThinking = false;
    bool hasUsage = false;
    int totalPromptTokens = 0;
    int totalCompletionTokens = 0;
    int totalAllTokens = 0;

    final stream = ClaudeCodeService.runCompletionStream(
      config: config,
      prompt: input.prompt,
      systemPrompt: input.systemPrompt,
      images: input.images,
    ).timeout(
      config.timeout,
      onTimeout: (sink) => sink.addError(
        TimeoutException(
          'Claude Code CLI timed out after ${config.timeout.inSeconds}s.',
        ),
      ),
    );

    await for (final event in stream) {
      dispatchClaudeCodeEvent(event);
      switch (event) {
        case ClaudeChunkEvent(:final text):
          if (text.isNotEmpty) {
            textBuffer.write(text);
            yield LLMStreamChunk(textDelta: text);
          }
        case ClaudeStatusEvent(:final message):
          final lower = message.toLowerCase();
          if (lower.contains('think') || lower.contains('reason')) {
            sawThinking = true;
          }
          yield LLMStreamChunk(textDelta: '', statusMessage: message);
        case ClaudeUsageEvent(
            :final promptTokens,
            :final completionTokens,
            :final totalTokens,
          ):
          hasUsage = true;
          totalPromptTokens += promptTokens;
          totalCompletionTokens += completionTokens;
          totalAllTokens += totalTokens;
        case ClaudeErrorEvent(:final message):
          throw Exception(message);
        case ClaudeDoneEvent():
          break;
        default:
          break;
      }
      if (event is ClaudeDoneEvent) break;
    }

    final rawText = textBuffer.toString();
    final extracted = tools.isNotEmpty
        ? extractTextualToolCalls(rawText, tools)
        : (toolCalls: const <LLMToolCall>[], cleanedText: rawText);
    yield LLMStreamChunk(
      textDelta: '',
      isDone: true,
      finalResponse: LLMResponse(
        text: extracted.cleanedText,
        toolCalls: extracted.toolCalls,
        usage: hasUsage
            ? LLMUsage(
                promptTokens: totalPromptTokens,
                completionTokens: totalCompletionTokens,
                totalTokens: totalAllTokens > 0
                    ? totalAllTokens
                    : totalPromptTokens + totalCompletionTokens,
              )
            : null,
        finishReason: extracted.toolCalls.isNotEmpty ? 'tool_calls' : 'stop',
        hadReasoning: sawThinking,
      ),
    );
  }

  /// Builds OpenAI chat messages with system prompt normalization. Visible for testing.
  static List<openai.ChatMessage> buildOpenAiChatMessages(
    List<ChatMessage> messages,
    String? systemPrompt,
  ) => _buildOpenAiChatMessages(messages, systemPrompt);

  /// Builds Ollama chat messages with system prompt normalization. Visible for testing.
  static List<ollama.ChatMessage> buildOllamaChatMessages(
    List<ChatMessage> messages,
    String? systemPrompt,
  ) => _buildOllamaChatMessages(messages, systemPrompt);

  /// Sanitizes an OpenAI-compatible JSON message sequence for strict Jinja
  /// chat templates (`llama.cpp` / Mistral / Qwen / Devstral): merges leading
  /// system messages, converts mid-conversation system/orphan-tool messages into
  /// `user` notices, and merges consecutive `user` or plain `assistant` turns
  /// so roles strictly alternate `user ↔ assistant` while keeping valid
  /// `assistant(tool_calls) → tool+` blocks intact. Visible for testing.
  static List<Map<String, dynamic>> sanitizeOpenAiCompatibleMessages(
    List<Map<String, dynamic>> messages, {
    bool isMistral = false,
  }) => _OpenAiCompatiblePatchClient._sanitizeMessagesList(
    messages,
    isMistral: isMistral,
  );

  static String? _normalizedReasoningEffort(LlmConfig config) {
    final raw = config.reasoningEffort?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  static String? _normalizeFinishReason(String? raw) {
    final trimmed = raw?.trim().toLowerCase();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  static openai.ReasoningEffort? _parseOpenAiReasoningEffort(String? raw) {
    if (raw == null) return null;
    return switch (raw.toLowerCase()) {
      'none' => openai.ReasoningEffort.none,
      'minimal' => openai.ReasoningEffort.minimal,
      'low' => openai.ReasoningEffort.low,
      'medium' => openai.ReasoningEffort.medium,
      'high' => openai.ReasoningEffort.high,
      'xhigh' => openai.ReasoningEffort.xhigh,
      'max' => openai.ReasoningEffort.max,
      _ => null,
    };
  }

  static String? _customOpenAiReasoningEffort(LlmConfig config) {
    final raw = _normalizedReasoningEffort(config);
    if (raw == null) return null;
    return _parseOpenAiReasoningEffort(raw) == null ? raw : null;
  }

  static anthropic.OutputConfig? _buildAnthropicOutputConfig(LlmConfig config) {
    final raw = _normalizedReasoningEffort(config);
    if (raw == null) return null;
    final level = switch (raw.toLowerCase()) {
      'minimal' || 'low' => anthropic.EffortLevel.low,
      'medium' => anthropic.EffortLevel.medium,
      'high' => anthropic.EffortLevel.high,
      'xhigh' => anthropic.EffortLevel.xhigh,
      'max' => anthropic.EffortLevel.max,
      _ => null,
    };
    return level != null ? anthropic.OutputConfig(effort: level) : null;
  }

  static anthropic.ThinkingConfig? _buildAnthropicThinkingConfig(
    LlmConfig config,
  ) {
    final raw = _normalizedReasoningEffort(config);
    if (raw != null && raw.toLowerCase() == 'none') {
      return anthropic.ThinkingConfig.disabled();
    }
    if (config.thinking) {
      return anthropic.ThinkingConfig.adaptive();
    }
    return null;
  }

  static gemini.ThinkingConfig? _buildGeminiThinkingConfig(LlmConfig config) {
    final raw = _normalizedReasoningEffort(config);
    if (raw == null && !config.thinking) return null;

    final isV3 = _isGemini3OrNewer(config.model);
    final includeThoughts = config.thinking ? true : null;

    if (isV3) {
      if (raw == null) {
        return const gemini.ThinkingConfig(includeThoughts: true);
      }
      return switch (raw.toLowerCase()) {
        'none' => const gemini.ThinkingConfig(
          thinkingLevel: gemini.ThinkingLevel.minimal,
        ),
        'minimal' => gemini.ThinkingConfig(
          thinkingLevel: gemini.ThinkingLevel.minimal,
          includeThoughts: includeThoughts,
        ),
        'low' => gemini.ThinkingConfig(
          thinkingLevel: gemini.ThinkingLevel.low,
          includeThoughts: includeThoughts,
        ),
        'medium' => gemini.ThinkingConfig(
          thinkingLevel: gemini.ThinkingLevel.medium,
          includeThoughts: includeThoughts,
        ),
        'high' || 'xhigh' || 'max' => gemini.ThinkingConfig(
          thinkingLevel: gemini.ThinkingLevel.high,
          includeThoughts: includeThoughts,
        ),
        _ => config.thinking
            ? const gemini.ThinkingConfig(includeThoughts: true)
            : null,
      };
    }

    if (raw == null) {
      return const gemini.ThinkingConfig(
        thinkingBudget: -1,
        includeThoughts: true,
      );
    }
    return switch (raw.toLowerCase()) {
      'none' => const gemini.ThinkingConfig(thinkingBudget: 0),
      'minimal' => gemini.ThinkingConfig(
        thinkingBudget: 1024,
        includeThoughts: includeThoughts,
      ),
      'low' => gemini.ThinkingConfig(
        thinkingBudget: 2048,
        includeThoughts: includeThoughts,
      ),
      'medium' => gemini.ThinkingConfig(
        thinkingBudget: 8192,
        includeThoughts: includeThoughts,
      ),
      'high' || 'xhigh' || 'max' => gemini.ThinkingConfig(
        thinkingBudget: 24576,
        includeThoughts: includeThoughts,
      ),
      _ => config.thinking
          ? const gemini.ThinkingConfig(
              thinkingBudget: -1,
              includeThoughts: true,
            )
          : null,
    };
  }

  static ollama.ThinkValue? _buildOllamaThinkValue(LlmConfig config) {
    final raw = _normalizedReasoningEffort(config);
    if (raw != null) {
      return switch (raw.toLowerCase()) {
        'none' => const ollama.ThinkValue.enabled(false),
        'low' => const ollama.ThinkValue.level(ollama.ThinkLevel.low),
        'medium' => const ollama.ThinkValue.level(ollama.ThinkLevel.medium),
        'high' => const ollama.ThinkValue.level(ollama.ThinkLevel.high),
        'max' => const ollama.ThinkValue.level(ollama.ThinkLevel.max),
        _ => ollama.ThinkValue.string(raw),
      };
    }
    if (config.thinking) {
      return const ollama.ThinkValue.enabled(true);
    }
    return null;
  }

  static String _resolveImageMimeType(
    Uint8List? bytes,
    String? base64Data,
    String fallback,
  ) {
    Uint8List? sample = bytes;
    if ((sample == null || sample.length < 12) &&
        base64Data != null &&
        base64Data.trim().isNotEmpty) {
      try {
        sample = base64Decode(base64Data.trim());
      } catch (_) {}
    }
    if (sample != null) {
      if (sample.length >= 4 &&
          sample[0] == 0x89 &&
          sample[1] == 0x50 &&
          sample[2] == 0x4E &&
          sample[3] == 0x47) {
        return 'image/png';
      }
      if (sample.length >= 3 &&
          sample[0] == 0xFF &&
          sample[1] == 0xD8 &&
          sample[2] == 0xFF) {
        return 'image/jpeg';
      }
      if (sample.length >= 4 &&
          sample[0] == 0x47 &&
          sample[1] == 0x49 &&
          sample[2] == 0x46 &&
          sample[3] == 0x38) {
        return 'image/gif';
      }
      if (sample.length >= 12 &&
          sample[0] == 0x52 &&
          sample[1] == 0x49 &&
          sample[2] == 0x46 &&
          sample[3] == 0x46 &&
          sample[8] == 0x57 &&
          sample[9] == 0x45 &&
          sample[10] == 0x42 &&
          sample[11] == 0x50) {
        return 'image/webp';
      }
    }
    final cleanFallback = fallback.trim().toLowerCase();
    return cleanFallback.isNotEmpty ? cleanFallback : 'image/png';
  }

  static anthropic.ImageMediaType _toAnthropicImageMediaType(String mimeType) {
    return switch (mimeType.trim().toLowerCase()) {
      'image/png' => anthropic.ImageMediaType.png,
      'image/webp' => anthropic.ImageMediaType.webp,
      'image/gif' => anthropic.ImageMediaType.gif,
      _ => anthropic.ImageMediaType.jpeg,
    };
  }

  // ═══════════════════════════════════════════════════════════════
  // 1. OpenAI Adapter
  // ═══════════════════════════════════════════════════════════════
  static List<openai.ChatMessage> _buildOpenAiChatMessages(
    List<ChatMessage> messages,
    String? systemPrompt,
  ) {
    final List<openai.ChatMessage> openAiMsgs = [];
    final List<String> systemParts = [];

    if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
      systemParts.add(systemPrompt.trim());
    }

    int i = 0;
    // Consume any leading ChatRole.system messages and merge them into systemParts
    while (i < messages.length && messages[i].role == ChatRole.system) {
      final content = messages[i].content.trim();
      if (content.isNotEmpty) {
        systemParts.add(content);
      }
      i++;
    }

    // Exactly one system message at index 0 if any system instruction or summary exists
    if (systemParts.isNotEmpty) {
      openAiMsgs.add(openai.ChatMessage.system(systemParts.join('\n\n')));
    }

    while (i < messages.length) {
      final msg = messages[i];
      if (msg.role == ChatRole.system) {
        // Any subsequent/mid-conversation system message MUST NOT be emitted
        // as a 'system' role, because Jinja templates (e.g. Qwen, Llama, Mistral)
        // fail with HTTP 500: "System message must be at the beginning".
        // Instead, emit it safely as a user context notice.
        if (msg.content.trim().isNotEmpty) {
          openAiMsgs.add(
            openai.ChatMessage.user('[System Notice]: ${msg.content.trim()}'),
          );
        }
        i++;
      } else if (msg.role == ChatRole.user) {
        final parts = <openai.ContentPart>[];
        final addedImageUris = <String>{};
        bool hasTextPart = false;
        if (msg.parts != null && msg.parts!.isNotEmpty) {
          for (final part in msg.parts!) {
            if (part is TextPart && part.text.isNotEmpty) {
              hasTextPart = true;
              parts.add(openai.ContentPart.text(part.text));
            } else if (part is ImagePart) {
              String? uri;
              if (part.url != null && part.url!.trim().isNotEmpty) {
                uri = part.url!.trim();
              } else if (part.bytes != null && part.bytes!.isNotEmpty) {
                final mime = _resolveImageMimeType(
                  part.bytes,
                  null,
                  part.mimeType,
                );
                final base64Str = base64Encode(part.bytes!);
                uri = 'data:$mime;base64,$base64Str';
              } else if (part.base64 != null &&
                  part.base64!.trim().isNotEmpty) {
                final rawB64 = part.base64!.trim();
                final mime = _resolveImageMimeType(null, rawB64, part.mimeType);
                uri = 'data:$mime;base64,$rawB64';
              }
              if (uri != null && addedImageUris.add(uri)) {
                parts.add(openai.ContentPart.imageUrl(uri));
              }
            } else if (part is DocumentPart) {
              if (part.textContent != null && part.textContent!.isNotEmpty) {
                parts.add(
                  openai.ContentPart.text(
                    '[Document: ${part.fileName}]\n${part.textContent}',
                  ),
                );
              }
            }
          }
        }
        if (msg.attachments != null && msg.attachments!.isNotEmpty) {
          for (final att in msg.attachments!) {
            if (att.bytes != null &&
                att.bytes!.isNotEmpty &&
                att.mimeType.toLowerCase().startsWith('image/')) {
              final mime = _resolveImageMimeType(att.bytes, null, att.mimeType);
              final base64Str = base64Encode(att.bytes!);
              final dataUri = 'data:$mime;base64,$base64Str';
              if (addedImageUris.add(dataUri)) {
                parts.add(openai.ContentPart.imageUrl(dataUri));
              }
            }
          }
        }
        if (parts.isNotEmpty) {
          if (!hasTextPart && msg.content.isNotEmpty) {
            parts.insert(0, openai.ContentPart.text(msg.content));
          }
          openAiMsgs.add(openai.ChatMessage.user(parts));
        } else {
          openAiMsgs.add(openai.ChatMessage.user(msg.content));
        }
        i++;
      } else if (msg.role == ChatRole.tool) {
        final toolResults = <ChatMessage>[];
        while (i < messages.length && messages[i].role == ChatRole.tool) {
          toolResults.add(messages[i]);
          i++;
        }

        openai.AssistantMessage? lastAssistant;
        for (int k = openAiMsgs.length - 1; k >= 0; k--) {
          final m = openAiMsgs[k];
          if (m is openai.AssistantMessage) {
            lastAssistant = m;
            break;
          }
          if (m is! openai.ToolMessage) break;
        }

        if (lastAssistant == null ||
            lastAssistant.toolCalls == null ||
            lastAssistant.toolCalls!.isEmpty) {
          final syntheticCalls = toolResults
              .map(
                (t) => openai.ToolCall.functionCall(
                  id: t.id.isNotEmpty ? t.id : 'call_${_uuid.v4()}',
                  call: openai.FunctionCall.fromMap(
                    name: t.toolName ?? 'tool',
                    arguments: {},
                  ),
                ),
              )
              .toList();
          openAiMsgs.add(
            openai.ChatMessage.assistant(
              content: '',
              toolCalls: syntheticCalls,
            ),
          );
          for (int idx = 0; idx < toolResults.length; idx++) {
            final t = toolResults[idx];
            final callId = syntheticCalls[idx].id;
            openAiMsgs.add(
              openai.ChatMessage.tool(
                toolCallId: callId,
                content: t.content.isNotEmpty ? t.content : '(empty result)',
              ),
            );
          }
        } else {
          final existingCallIds = lastAssistant.toolCalls!
              .map((tc) => tc.id)
              .toSet();
          for (int idx = 0; idx < toolResults.length; idx++) {
            final t = toolResults[idx];
            String callId = t.id;
            if (!existingCallIds.contains(callId)) {
              if (idx < lastAssistant.toolCalls!.length) {
                callId = lastAssistant.toolCalls![idx].id;
              } else {
                callId = t.id.isNotEmpty ? t.id : 'call_${_uuid.v4()}';
              }
            }
            openAiMsgs.add(
              openai.ChatMessage.tool(
                toolCallId: callId,
                content: t.content.isNotEmpty ? t.content : '(empty result)',
              ),
            );
          }
        }
      } else if (msg.role == ChatRole.assistant) {
        final textParts = <String>[];
        final toolCalls = <openai.ToolCall>[];

        while (i < messages.length && messages[i].role == ChatRole.assistant) {
          final aMsg = messages[i];
          if (aMsg.type == MessageType.toolCall && aMsg.toolName != null) {
            toolCalls.add(
              openai.ToolCall.functionCall(
                id: aMsg.id,
                call: openai.FunctionCall.fromMap(
                  name: aMsg.toolName!,
                  arguments: aMsg.toolArguments ?? {},
                ),
              ),
            );
          } else if (aMsg.content.isNotEmpty) {
            textParts.add(aMsg.content);
          }
          i++;
        }

        final combinedText = textParts.join('\n');
        if (toolCalls.isNotEmpty) {
          openAiMsgs.add(
            openai.ChatMessage.assistant(
              content: combinedText,
              toolCalls: toolCalls,
            ),
          );
        } else if (combinedText.isNotEmpty) {
          openAiMsgs.add(openai.ChatMessage.assistant(content: combinedText));
        }
      } else {
        i++;
      }
    }

    int firstNonSystemIdx = openAiMsgs.indexWhere(
      (m) => m is! openai.SystemMessage,
    );
    if (firstNonSystemIdx != -1 &&
        openAiMsgs[firstNonSystemIdx] is! openai.UserMessage) {
      openAiMsgs.insert(
        firstNonSystemIdx,
        openai.ChatMessage.user('Continue.'),
      );
    }

    return openAiMsgs;
  }

  /// Returns a new list of [tools] sorted deterministically by `name` (with
  /// `description` as tie-breaker) so serialized tool schemas remain
  /// byte-identical for KV prefix caching across async MCP server connects.
  static List<MCPTool> sortToolsDeterministically(List<MCPTool> tools) {
    final sorted = List<MCPTool>.from(tools);
    sorted.sort((a, b) {
      final cmp = a.name.compareTo(b.name);
      if (cmp != 0) return cmp;
      return (a.description ?? '').compareTo(b.description ?? '');
    });
    return sorted;
  }

  /// Builds deterministically ordered OpenAI tool definitions with sorted
  /// nested JSON Schema keys. Visible for testing.
  static List<openai.Tool> buildOpenAiTools(
    List<MCPTool> tools, {
    bool useNativeToolCall = true,
  }) {
    if (tools.isEmpty || !useNativeToolCall) return const [];
    return sortToolsDeterministically(tools)
        .map(
          (t) => openai.Tool.function(
            name: t.name,
            description: t.description ?? '',
            parameters: sanitizeSchemaForLlm(t.inputSchema),
          ),
        )
        .toList(growable: false);
  }

  /// Attaches volatile per-turn context (such as current date/time, timezone,
  /// or active dynamic skill instructions) to the last `user` message rather
  /// than mutating the leading `system` prompt, preserving Disk KV prefix
  /// caching across turns, days, and restarts.
  static List<ChatMessage> attachDynamicContextToUserTurn(
    List<ChatMessage> messages,
    String? dynamicContext,
  ) {
    final trimmed = dynamicContext?.trim() ?? '';
    if (trimmed.isEmpty) return messages;

    final copy = List<ChatMessage>.from(messages);
    final prefix = '[Runtime Context]\n$trimmed';
    final lastUserIdx = copy.lastIndexWhere((m) => m.role == ChatRole.user);
    if (lastUserIdx != -1) {
      final existing = copy[lastUserIdx];
      final newContent = existing.content.trim().isNotEmpty
          ? '$prefix\n\n${existing.content}'
          : prefix;
      copy[lastUserIdx] = existing.copyWith(content: newContent);
    } else {
      copy.add(ChatMessage.user(prefix));
    }
    return copy;
  }

  /// Cleans and sanitizes a tool input schema so that LLM providers (including Gemini,
  /// OpenAI, Anthropic, DeepInfra, and Ollama) receive standard, self-contained JSON Schemas
  /// without unresolved external `$ref` pointers (e.g. references to undefined schemas).
  ///
  /// Map keys are sorted alphabetically at every nesting level so serialized
  /// tool JSON remains byte-identical for KV prefix caching.
  static Map<String, dynamic> sanitizeSchemaForLlm(
    Map<String, dynamic>? schema,
  ) {
    if (schema == null) {
      return {'properties': <String, dynamic>{}, 'type': 'object'};
    }
    final result = <String, dynamic>{};
    final sortedKeys = schema.keys.toList()..sort();

    for (final key in sortedKeys) {
      final val = schema[key];
      if (key == r'$ref') {
        final refStr = val.toString().toLowerCase();
        if (refStr.contains('string')) {
          result['type'] = 'string';
        } else if (refStr.contains('number') ||
            refStr.contains('integer') ||
            refStr.contains('float') ||
            refStr.contains('double')) {
          result['type'] = 'number';
        } else if (refStr.contains('bool')) {
          result['type'] = 'boolean';
        } else if (refStr.contains('array') || refStr.contains('list')) {
          result['type'] = 'array';
          result['items'] = {'type': 'string'};
        } else {
          result['type'] = 'object';
        }
        continue;
      }

      if (val is Map<String, dynamic>) {
        result[key] = sanitizeSchemaForLlm(val);
      } else if (val is Map) {
        result[key] = sanitizeSchemaForLlm(Map<String, dynamic>.from(val));
      } else if (val is List) {
        result[key] = val.map((item) {
          if (item is Map<String, dynamic>) {
            return sanitizeSchemaForLlm(item);
          } else if (item is Map) {
            return sanitizeSchemaForLlm(Map<String, dynamic>.from(item));
          }
          return item;
        }).toList();
      } else {
        result[key] = val;
      }
    }

    if (!result.containsKey('type') && result.containsKey('properties')) {
      result['type'] = 'object';
    }

    final finalKeys = result.keys.toList()..sort();
    return <String, dynamic>{for (final k in finalKeys) k: result[k]};
  }

  static Future<LLMResponse> _generateOpenAIWithClient(
    openai.OpenAIClient client,
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async {
    final openAiMsgs = _buildOpenAiChatMessages(messages, systemPrompt);

    final openAiTools = buildOpenAiTools(
      tools,
      useNativeToolCall: config.useNativeToolCall,
    );

    final model =
        config.model.trim().isNotEmpty ? config.model.trim() : 'gpt-4o-mini';
    final isReasoningModel = _isOpenAiReasoningModel(model);
    final normalizedModel = model.toLowerCase().startsWith('openai/')
        ? model.toLowerCase().substring(7)
        : model.toLowerCase();
    final reasoningEffortRaw = _normalizedReasoningEffort(config);
    final isGpt5None =
        RegExp(r'^gpt-5($|[-._])').hasMatch(normalizedModel) &&
        reasoningEffortRaw?.toLowerCase() == 'none';
    final omitSampling = isReasoningModel && !isGpt5None;
    final useMaxCompletionTokens =
        config.provider == LlmProvider.openai || isReasoningModel;

    final response = await client.chat.completions.create(
      openai.ChatCompletionCreateRequest(
        model: model,
        messages: openAiMsgs,
        tools: openAiTools.isNotEmpty ? openAiTools : null,
        temperature: omitSampling ? null : config.temperature,
        maxTokens: !useMaxCompletionTokens && config.maxTokens > 0
            ? config.maxTokens
            : null,
        maxCompletionTokens: useMaxCompletionTokens && config.maxTokens > 0
            ? config.maxTokens
            : null,
        topP: omitSampling ? null : config.topP,
        seed: config.seed,
        reasoningEffort: _parseOpenAiReasoningEffort(reasoningEffortRaw),
      ),
    );

    final choice = response.choices.first;
    final answer = choice.message.content ?? '';
    final toolCalls = <LLMToolCall>[];

    if (choice.message.toolCalls != null) {
      for (final tc in choice.message.toolCalls!) {
        final tcType = tc.type;
        if (tcType.isEmpty || tcType == 'function') {
          final args = _decodeToolArguments(tc.function.arguments);
          toolCalls.add(
            LLMToolCall(id: tc.id, name: tc.function.name, arguments: args),
          );
        }
      }
    }

    var finalAnswer = answer;
    if (toolCalls.isEmpty &&
        tools.isNotEmpty &&
        finalAnswer.trim().isNotEmpty) {
      final extracted = extractTextualToolCalls(finalAnswer, tools);
      if (extracted.toolCalls.isNotEmpty) {
        toolCalls.addAll(extracted.toolCalls);
        finalAnswer = extracted.cleanedText;
      }
    }

    final rawUsage = response.usage;
    final usage = rawUsage != null
        ? LLMUsage(
            promptTokens: rawUsage.promptTokens,
            completionTokens: rawUsage.completionTokens ?? 0,
            totalTokens: rawUsage.totalTokens,
          )
        : null;
    final finishReason = _normalizeFinishReason(
      choice.finishReasonValue ?? choice.finishReason?.value,
    );
    final hadReasoning = choice.message.hasReasoningContent;

    return LLMResponse(
      text: finalAnswer,
      toolCalls: toolCalls,
      usage: usage,
      finishReason: finishReason,
      hadReasoning: hadReasoning,
    );
  }

  static Future<LLMResponse> _generateOpenAI(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async {
    final apiKey = config.apiKey.trim();
    final baseUrl = config.provider == LlmProvider.openai
        ? _normalizeOpenAiBaseUrl(config.baseUrl)
        : (config.baseUrl.trim().isNotEmpty
            ? config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '')
            : 'https://api.openai.com/v1');
    final customEffort = _customOpenAiReasoningEffort(config);
    final disableThinking =
        config.provider == LlmProvider.openaiCompatible &&
        _normalizedReasoningEffort(config)?.toLowerCase() == 'none';
    final oauthProvider = _resolveOAuthProvider(config);
    final cacheKey =
        '${config.provider.name}_${apiKey}_${baseUrl}_${config.timeout.inSeconds}_${customEffort ?? ''}_dt=${disableThinking}_${config.authMethod.configKey}_${oauthProvider?.id ?? ''}';
    final connectTimeout = config.timeout < const Duration(seconds: 60)
        ? config.timeout
        : const Duration(seconds: 60);
    final client = _getOrCreateClient(
      key: cacheKey,
      create: () => openai.OpenAIClient(
        config: openai.OpenAIConfig(
          authProvider: oauthProvider != null
              ? const _EmptyOpenAiAuthProvider()
              : openai.ApiKeyProvider(apiKey),
          baseUrl: baseUrl,
          timeout: config.timeout,
          connectTimeout: connectTimeout,
        ),
        httpClient: _OpenAiCompatiblePatchClient(
          _createHttpClient(),
          timeout: config.timeout,
          customReasoningEffort: customEffort,
          disableThinking: disableThinking,
          resolveAuthorizationHeader: oauthProvider != null
              ? () => _effectiveOAuthService().authorizationHeader(
                    oauthProvider,
                    apiKey: apiKey,
                  )
              : null,
        ),
      ),
    );
    return await _generateOpenAIWithClient(
      client,
      config,
      messages,
      tools,
      systemPrompt,
    );
  }

  static Future<LLMResponse> _generateMistral(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async {
    final apiKey = config.apiKey.trim();
    final rawBase = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final baseUrl = rawBase.isNotEmpty ? rawBase : 'https://api.mistral.ai/v1';
    final customEffort = _customOpenAiReasoningEffort(config);
    final oauthProvider = _resolveOAuthProvider(config);
    final cacheKey =
        'mistral_${apiKey}_${baseUrl}_${config.timeout.inSeconds}_${customEffort ?? ''}_${config.authMethod.configKey}_${oauthProvider?.id ?? ''}';
    final connectTimeout = config.timeout < const Duration(seconds: 60)
        ? config.timeout
        : const Duration(seconds: 60);
    final client = _getOrCreateClient(
      key: cacheKey,
      create: () => openai.OpenAIClient(
        config: openai.OpenAIConfig(
          authProvider: oauthProvider != null
              ? const _EmptyOpenAiAuthProvider()
              : openai.ApiKeyProvider(apiKey),
          baseUrl: baseUrl,
          timeout: config.timeout,
          connectTimeout: connectTimeout,
        ),
        httpClient: _MistralPatchClient(
          _createHttpClient(),
          timeout: config.timeout,
          customReasoningEffort: customEffort,
          resolveAuthorizationHeader: oauthProvider != null
              ? () => _effectiveOAuthService().authorizationHeader(
                    oauthProvider,
                    apiKey: apiKey,
                  )
              : null,
        ),
      ),
    );
    return await _generateOpenAIWithClient(
      client,
      config,
      messages,
      tools,
      systemPrompt,
    );
  }

  static Stream<LLMStreamChunk> _streamOpenAI(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) {
    final apiKey = config.apiKey.trim();
    final baseUrl = config.provider == LlmProvider.openai
        ? _normalizeOpenAiBaseUrl(config.baseUrl)
        : (config.baseUrl.trim().isNotEmpty
            ? config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '')
            : 'https://api.openai.com/v1');
    final customEffort = _customOpenAiReasoningEffort(config);
    final disableThinking =
        config.provider == LlmProvider.openaiCompatible &&
        _normalizedReasoningEffort(config)?.toLowerCase() == 'none';
    final oauthProvider = _resolveOAuthProvider(config);
    final cacheKey =
        '${config.provider.name}_${apiKey}_${baseUrl}_${config.timeout.inSeconds}_${customEffort ?? ''}_dt=${disableThinking}_${config.authMethod.configKey}_${oauthProvider?.id ?? ''}';
    final connectTimeout = config.timeout < const Duration(seconds: 60)
        ? config.timeout
        : const Duration(seconds: 60);
    final client = _getOrCreateClient(
      key: cacheKey,
      create: () => openai.OpenAIClient(
        config: openai.OpenAIConfig(
          authProvider: oauthProvider != null
              ? const _EmptyOpenAiAuthProvider()
              : openai.ApiKeyProvider(apiKey),
          baseUrl: baseUrl,
          timeout: config.timeout,
          connectTimeout: connectTimeout,
        ),
        httpClient: _OpenAiCompatiblePatchClient(
          _createHttpClient(),
          timeout: config.timeout,
          customReasoningEffort: customEffort,
          disableThinking: disableThinking,
          resolveAuthorizationHeader: oauthProvider != null
              ? () => _effectiveOAuthService().authorizationHeader(
                    oauthProvider,
                    apiKey: apiKey,
                  )
              : null,
        ),
      ),
    );
    return _streamOpenAIWithClient(
      client,
      config,
      messages,
      tools,
      systemPrompt,
    );
  }

  static Stream<LLMStreamChunk> _streamMistral(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) {
    final apiKey = config.apiKey.trim();
    final rawBase = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final baseUrl = rawBase.isNotEmpty ? rawBase : 'https://api.mistral.ai/v1';
    final customEffort = _customOpenAiReasoningEffort(config);
    final oauthProvider = _resolveOAuthProvider(config);
    final cacheKey =
        'mistral_${apiKey}_${baseUrl}_${config.timeout.inSeconds}_${customEffort ?? ''}_${config.authMethod.configKey}_${oauthProvider?.id ?? ''}';
    final connectTimeout = config.timeout < const Duration(seconds: 60)
        ? config.timeout
        : const Duration(seconds: 60);
    final client = _getOrCreateClient(
      key: cacheKey,
      create: () => openai.OpenAIClient(
        config: openai.OpenAIConfig(
          authProvider: oauthProvider != null
              ? const _EmptyOpenAiAuthProvider()
              : openai.ApiKeyProvider(apiKey),
          baseUrl: baseUrl,
          timeout: config.timeout,
          connectTimeout: connectTimeout,
        ),
        httpClient: _MistralPatchClient(
          _createHttpClient(),
          timeout: config.timeout,
          customReasoningEffort: customEffort,
          resolveAuthorizationHeader: oauthProvider != null
              ? () => _effectiveOAuthService().authorizationHeader(
                    oauthProvider,
                    apiKey: apiKey,
                  )
              : null,
        ),
      ),
    );
    return _streamOpenAIWithClient(
      client,
      config,
      messages,
      tools,
      systemPrompt,
    );
  }

  static Stream<LLMStreamChunk> _streamOpenAIWithClient(
    openai.OpenAIClient client,
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async* {
    final openAiMsgs = _buildOpenAiChatMessages(messages, systemPrompt);

    final openAiTools = buildOpenAiTools(
      tools,
      useNativeToolCall: config.useNativeToolCall,
    );

    final model =
        config.model.trim().isNotEmpty ? config.model.trim() : 'gpt-4o-mini';
    final isReasoningModel = _isOpenAiReasoningModel(model);
    final normalizedModel = model.toLowerCase().startsWith('openai/')
        ? model.toLowerCase().substring(7)
        : model.toLowerCase();
    final reasoningEffortRaw = _normalizedReasoningEffort(config);
    final isGpt5None =
        RegExp(r'^gpt-5($|[-._])').hasMatch(normalizedModel) &&
        reasoningEffortRaw?.toLowerCase() == 'none';
    final omitSampling = isReasoningModel && !isGpt5None;
    final useMaxCompletionTokens =
        config.provider == LlmProvider.openai || isReasoningModel;

    final stream = client.chat.completions.createStream(
      openai.ChatCompletionCreateRequest(
        model: model,
        messages: openAiMsgs,
        tools: openAiTools.isNotEmpty ? openAiTools : null,
        temperature: omitSampling ? null : config.temperature,
        maxTokens: !useMaxCompletionTokens && config.maxTokens > 0
            ? config.maxTokens
            : null,
        maxCompletionTokens: useMaxCompletionTokens && config.maxTokens > 0
            ? config.maxTokens
            : null,
        topP: omitSampling ? null : config.topP,
        seed: config.seed,
        reasoningEffort: _parseOpenAiReasoningEffort(reasoningEffortRaw),
      ),
    );

    final textBuffer = StringBuffer();
    final Map<int, Map<String, dynamic>> toolCallAccumulators = {};
    ({List<LLMToolCall> toolCalls, String cleanedText})? earlyTextualExtraction;

    bool timedOut = false;
    bool sawFinishReason = false;
    String? lastFinishReason;
    bool sawReasoningContent = false;
    LLMUsage? streamUsage;
    DateTime? lastHeartbeatAt;
    const heartbeatInterval = Duration(seconds: 5);

    Object? streamError;
    try {
      final timedStream = stream.timeout(
        config.timeout,
        onTimeout: (sink) {
          timedOut = true;
          sink.addError(
            TimeoutException(
              'LLM stream inactivity timeout after ${config.timeout.inSeconds}s',
              config.timeout,
            ),
          );
          sink.close();
        },
      );
      await for (final event in timedStream) {
        if (event.usage != null) {
          final rawUsage = event.usage!;
          streamUsage = LLMUsage(
            promptTokens: rawUsage.promptTokens,
            completionTokens: rawUsage.completionTokens ?? 0,
            totalTokens: rawUsage.totalTokens,
          );
        }
        final choice = event.choices?.firstOrNull;
        if (choice != null) {
          final chunkFinish = _normalizeFinishReason(
            choice.finishReasonValue ?? choice.finishReason?.value,
          );
          if (chunkFinish != null) {
            sawFinishReason = true;
            lastFinishReason = chunkFinish;
          }

          final reasoningText = choice.delta.hasReasoningContent
              ? (choice.delta.reasoningContent?.trim() ?? '')
              : '';
          final isHypuraStatus = reasoningText.startsWith('[Hypura]');
          if (choice.delta.hasReasoningContent && !isHypuraStatus) {
            sawReasoningContent = true;
          }

          final content = choice.delta.content;
          if (content != null && content.isNotEmpty) {
            textBuffer.write(content);
            yield LLMStreamChunk(textDelta: content);

            if (toolCallAccumulators.isEmpty && tools.isNotEmpty) {
              final currentText = textBuffer.toString();
              if (_hasCompletedToolCallDelimiter(currentText, content)) {
                final extracted = extractTextualToolCalls(currentText, tools);
                if (extracted.toolCalls.isNotEmpty) {
                  earlyTextualExtraction = extracted;
                  sawFinishReason = true;
                  break;
                }
              }
            }
          } else if (isHypuraStatus) {
            lastHeartbeatAt = DateTime.now();
            yield LLMStreamChunk(
              textDelta: '',
              statusMessage: reasoningText.replaceFirst(
                RegExp(r'^\[Hypura\]\s*'),
                '',
              ),
            );
          } else if (choice.delta.hasReasoningContent) {
            final now = DateTime.now();
            if (lastHeartbeatAt == null ||
                now.difference(lastHeartbeatAt) >= heartbeatInterval) {
              lastHeartbeatAt = now;
              yield const LLMStreamChunk(
                textDelta: '',
                statusMessage: 'Model reasoning...',
              );
            }
          }

          final deltas = choice.delta.toolCalls;
          if (deltas != null) {
            final now = DateTime.now();
            if (lastHeartbeatAt == null ||
                now.difference(lastHeartbeatAt) >= heartbeatInterval) {
              lastHeartbeatAt = now;
              yield const LLMStreamChunk(
                textDelta: '',
                statusMessage: 'Preparing tool call...',
              );
            }
            for (final d in deltas) {
              final idx = d.index;
              final acc = toolCallAccumulators.putIfAbsent(
                idx,
                () => <String, dynamic>{
                  'id': '',
                  'name': '',
                  'arguments': StringBuffer(),
                },
              );
              final dId = d.id;
              if (dId != null && dId.isNotEmpty) {
                acc['id'] = dId;
              }
              final fnName = d.function?.name;
              if (fnName != null && fnName.isNotEmpty) {
                final existing = acc['name'] as String;
                if (existing.isEmpty) {
                  acc['name'] = fnName;
                } else if (fnName != existing && !existing.endsWith(fnName)) {
                  acc['name'] = '$existing$fnName';
                }
              }
              final fnArgs = d.function?.arguments;
              if (fnArgs != null && fnArgs.isNotEmpty) {
                (acc['arguments'] as StringBuffer).write(fnArgs);
              }
            }
          }

          // Emit a zero-delta keep-alive tick on empty SSE heartbeat chunks so
          // upstream stall timers reset during long cold prefills without
          // overwriting any live [Hypura] status banner.
          if ((content == null || content.isEmpty) &&
              !isHypuraStatus &&
              !choice.delta.hasReasoningContent &&
              deltas == null &&
              chunkFinish == null) {
            final now = DateTime.now();
            if (lastHeartbeatAt == null ||
                now.difference(lastHeartbeatAt) >= heartbeatInterval) {
              lastHeartbeatAt = now;
              yield const LLMStreamChunk(textDelta: '');
            }
          }
        }
      }
    } catch (e) {
      streamError = e;
    }

    if (textBuffer.isEmpty && toolCallAccumulators.isEmpty) {
      // On inactivity timeout, propagate immediately so callers can clear
      // stale HTTP connections and retry cleanly instead of waiting a second
      // full timeout on the same stalled client.
      if (timedOut || streamError is TimeoutException) {
        throw streamError ??
            TimeoutException(
              'LLM stream inactivity timeout after ${config.timeout.inSeconds}s',
              config.timeout,
            );
      }
      if (streamError == null &&
          sawFinishReason &&
          (lastFinishReason == 'length' || lastFinishReason == 'max_tokens')) {
        yield LLMStreamChunk(
          textDelta: '',
          isDone: true,
          finalResponse: LLMResponse(
            text: '',
            toolCalls: const [],
            usage: streamUsage,
            finishReason: lastFinishReason,
            hadReasoning: sawReasoningContent,
          ),
        );
        return;
      }
      try {
        final fallback = await _generateOpenAIWithClient(
          client,
          config,
          messages,
          tools,
          systemPrompt,
        ).timeout(config.timeout);
        if (fallback.text.isNotEmpty) {
          yield LLMStreamChunk(textDelta: fallback.text);
        }
        yield LLMStreamChunk(
          textDelta: '',
          isDone: true,
          finalResponse: fallback,
        );
        return;
      } catch (e) {
        if (streamError != null) {
          throw streamError;
        }
        rethrow;
      }
    }

    // Guard against mid-stream drops: if the stream errored or timed out before
    // receiving a finish_reason, reject the truncated fragment so callers can retry.
    if ((timedOut || streamError != null) && !sawFinishReason) {
      throw IncompleteStreamException(
        'LLM stream terminated prematurely before completion',
        partialText: textBuffer.toString(),
        cause: streamError,
      );
    }

    final toolCalls = <LLMToolCall>[];
    for (final acc in toolCallAccumulators.values) {
      final id = acc['id'] as String;
      final name = acc['name'] as String;
      final argsStr = (acc['arguments'] as StringBuffer).toString();
      final args = _decodeToolArguments(argsStr);
      if (name.isNotEmpty) {
        toolCalls.add(
          LLMToolCall(
            id: id.isNotEmpty ? id : 'call_${name}_${_uuid.v4()}',
            name: name,
            arguments: args,
          ),
        );
      }
    }

    var finalText = textBuffer.toString();
    if (toolCalls.isEmpty && earlyTextualExtraction != null) {
      toolCalls.addAll(earlyTextualExtraction.toolCalls);
      finalText = earlyTextualExtraction.cleanedText;
    } else if (toolCalls.isEmpty &&
        tools.isNotEmpty &&
        finalText.trim().isNotEmpty) {
      final extracted = extractTextualToolCalls(finalText, tools);
      if (extracted.toolCalls.isNotEmpty) {
        toolCalls.addAll(extracted.toolCalls);
        finalText = extracted.cleanedText;
      }
    }

    yield LLMStreamChunk(
      textDelta: '',
      isDone: true,
      finalResponse: LLMResponse(
        text: finalText,
        toolCalls: toolCalls,
        usage: streamUsage,
        finishReason: lastFinishReason,
        hadReasoning: sawReasoningContent,
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 2. Anthropic Claude Adapter
  // ═══════════════════════════════════════════════════════════════
  static List<anthropic.InputMessage> _buildAnthropicMessages(
    List<ChatMessage> messages,
  ) {
    final List<
      MapEntry<anthropic.MessageRole, List<anthropic.InputContentBlock>>
    >
    grouped = [];

    final List<String> pendingAssistantToolUseIds = [];
    bool canAcceptToolResult = false;

    for (final msg in messages) {
      if (msg.role == ChatRole.system) continue;

      final isAssistant = (msg.role == ChatRole.assistant);
      final anthropicRole = isAssistant
          ? anthropic.MessageRole.assistant
          : anthropic.MessageRole.user;

      final List<anthropic.InputContentBlock> blocks = [];
      if (msg.role == ChatRole.user) {
        final addedImageB64 = <String>{};
        bool hasTextPart = false;

        if (msg.parts != null && msg.parts!.isNotEmpty) {
          for (final part in msg.parts!) {
            if (part is TextPart && part.text.isNotEmpty) {
              hasTextPart = true;
              blocks.add(anthropic.InputContentBlock.text(part.text));
            } else if (part is ImagePart) {
              String? b64;
              String mime = part.mimeType;
              if (part.bytes != null && part.bytes!.isNotEmpty) {
                b64 = base64Encode(part.bytes!);
                mime = _resolveImageMimeType(part.bytes, null, part.mimeType);
              } else if (part.base64 != null &&
                  part.base64!.trim().isNotEmpty) {
                b64 = part.base64!.trim();
                mime = _resolveImageMimeType(null, b64, part.mimeType);
              }
              if (b64 != null) {
                if (addedImageB64.add(b64)) {
                  blocks.add(
                    anthropic.InputContentBlock.image(
                      anthropic.ImageSource.base64(
                        data: b64,
                        mediaType: _toAnthropicImageMediaType(mime),
                      ),
                    ),
                  );
                }
              } else if (part.url != null && part.url!.trim().isNotEmpty) {
                blocks.add(
                  anthropic.InputContentBlock.image(
                    anthropic.ImageSource.url(part.url!.trim()),
                  ),
                );
              }
            } else if (part is DocumentPart) {
              if (part.textContent != null && part.textContent!.isNotEmpty) {
                blocks.add(
                  anthropic.InputContentBlock.text(
                    '[Document: ${part.fileName}]\n${part.textContent}',
                  ),
                );
              }
            }
          }
        }

        if (!hasTextPart && msg.content.isNotEmpty) {
          blocks.insert(0, anthropic.InputContentBlock.text(msg.content));
        }

        if (msg.attachments != null) {
          for (final att in msg.attachments!) {
            if (att.bytes != null &&
                att.bytes!.isNotEmpty &&
                att.mimeType.toLowerCase().startsWith('image/')) {
              final b64 = base64Encode(att.bytes!);
              if (addedImageB64.add(b64)) {
                final mime = _resolveImageMimeType(
                  att.bytes,
                  null,
                  att.mimeType,
                );
                blocks.add(
                  anthropic.InputContentBlock.image(
                    anthropic.ImageSource.base64(
                      data: b64,
                      mediaType: _toAnthropicImageMediaType(mime),
                    ),
                  ),
                );
              }
            }
          }
        }

        if (blocks.isEmpty) continue;
        pendingAssistantToolUseIds.clear();
        canAcceptToolResult = false;
      } else if (msg.role == ChatRole.assistant) {
        if (msg.type == MessageType.toolCall) {
          final continuingAssistant =
              grouped.isNotEmpty &&
              grouped.last.key == anthropic.MessageRole.assistant;
          if (!continuingAssistant) {
            pendingAssistantToolUseIds.clear();
          }
          var toolUseId = msg.id.trim().isNotEmpty
              ? msg.id.trim()
              : 'toolu_${_uuid.v4()}';
          if (pendingAssistantToolUseIds.contains(toolUseId)) {
            toolUseId = '${toolUseId}_${pendingAssistantToolUseIds.length}';
          }
          pendingAssistantToolUseIds.add(toolUseId);
          canAcceptToolResult = true;
          blocks.add(
            anthropic.InputContentBlock.toolUse(
              id: toolUseId,
              name: msg.toolName ?? '',
              input: msg.toolArguments ?? {},
            ),
          );
        } else {
          if (msg.content.isEmpty) continue;
          if (grouped.isEmpty ||
              grouped.last.key != anthropic.MessageRole.assistant) {
            pendingAssistantToolUseIds.clear();
            canAcceptToolResult = false;
          }
          blocks.add(anthropic.InputContentBlock.text(msg.content));
        }
      } else if (msg.role == ChatRole.tool) {
        String? resolvedId;
        if (canAcceptToolResult && pendingAssistantToolUseIds.isNotEmpty) {
          if (pendingAssistantToolUseIds.contains(msg.id)) {
            resolvedId = msg.id;
            pendingAssistantToolUseIds.remove(msg.id);
          } else {
            resolvedId = pendingAssistantToolUseIds.removeAt(0);
          }
        }
        if (resolvedId != null) {
          blocks.add(
            anthropic.InputContentBlock.toolResultText(
              toolUseId: resolvedId,
              text: msg.content,
            ),
          );
        } else {
          blocks.add(
            anthropic.InputContentBlock.text(
              '[Tool result (${msg.toolName ?? 'tool'}): ${msg.content}]',
            ),
          );
        }
      }

      if (blocks.isEmpty) continue;

      if (grouped.isNotEmpty && grouped.last.key == anthropicRole) {
        grouped.last.value.addAll(blocks);
      } else {
        grouped.add(MapEntry(anthropicRole, blocks));
      }
    }

    // 2a. Ensure grouped.first is always anthropic.MessageRole.user.
    while (grouped.isNotEmpty &&
        grouped.first.key != anthropic.MessageRole.user) {
      if (grouped.length == 1) {
        final converted = <anthropic.InputContentBlock>[];
        for (final block in grouped.first.value) {
          if (block is anthropic.TextInputBlock) {
            converted.add(block);
          } else if (block is anthropic.ToolUseInputBlock) {
            converted.add(
              anthropic.InputContentBlock.text('Executed tool ${block.name}'),
            );
          }
        }
        if (converted.isEmpty) {
          grouped.removeAt(0);
        } else {
          grouped[0] = MapEntry(anthropic.MessageRole.user, converted);
        }
        break;
      } else {
        grouped.removeAt(0);
      }
    }

    // 2b. Validate every ToolResultInputBlock in every user message matches an
    // unused ToolUseInputBlock in the immediately preceding assistant message.
    for (int idx = 0; idx < grouped.length; idx++) {
      if (grouped[idx].key != anthropic.MessageRole.user) continue;
      final prevToolUseIds = <String>{};
      if (idx > 0 && grouped[idx - 1].key == anthropic.MessageRole.assistant) {
        for (final prevBlock in grouped[idx - 1].value) {
          if (prevBlock is anthropic.ToolUseInputBlock) {
            prevToolUseIds.add(prevBlock.id);
          }
        }
      }
      final seenResultIds = <String>{};
      final userBlocks = grouped[idx].value;
      for (int j = 0; j < userBlocks.length; j++) {
        final b = userBlocks[j];
        if (b is anthropic.ToolResultInputBlock) {
          if (prevToolUseIds.contains(b.toolUseId) &&
              seenResultIds.add(b.toolUseId)) {
            continue;
          }
          final textParts = <String>[];
          if (b.content != null) {
            for (final item in b.content!) {
              if (item is anthropic.ToolResultTextContent &&
                  item.text.isNotEmpty) {
                textParts.add(item.text);
              }
            }
          }
          final extractedText = textParts.join('\n');
          userBlocks[j] = anthropic.InputContentBlock.text(
            '[Tool result: $extractedText]',
          );
        }
      }
    }

    // 2c. Ensure every ToolUseInputBlock in an assistant message has a matching
    // ToolResultInputBlock in the immediately following user message.
    for (int idx = 0; idx < grouped.length; idx++) {
      if (grouped[idx].key != anthropic.MessageRole.assistant) continue;
      final toolUseIds = <String>[];
      for (final block in grouped[idx].value) {
        if (block is anthropic.ToolUseInputBlock) {
          toolUseIds.add(block.id);
        }
      }
      if (toolUseIds.isEmpty) continue;

      final nextIsUser =
          idx + 1 < grouped.length &&
          grouped[idx + 1].key == anthropic.MessageRole.user;
      final matchedResultIds = <String>{};
      int insertAt = 0;
      if (nextIsUser) {
        final nextBlocks = grouped[idx + 1].value;
        for (int j = 0; j < nextBlocks.length; j++) {
          final b = nextBlocks[j];
          if (b is anthropic.ToolResultInputBlock) {
            matchedResultIds.add(b.toolUseId);
            insertAt = j + 1;
          }
        }
      }

      final syntheticBlocks = <anthropic.InputContentBlock>[];
      for (final id in toolUseIds) {
        if (!matchedResultIds.contains(id)) {
          syntheticBlocks.add(
            anthropic.InputContentBlock.toolResultText(
              toolUseId: id,
              text: 'Tool call interrupted before completion.',
            ),
          );
        }
      }

      if (syntheticBlocks.isNotEmpty) {
        if (nextIsUser) {
          grouped[idx + 1].value.insertAll(insertAt, syntheticBlocks);
        } else {
          grouped.add(MapEntry(anthropic.MessageRole.user, syntheticBlocks));
        }
      }
    }

    return [
      for (final entry in grouped)
        if (entry.key == anthropic.MessageRole.assistant)
          anthropic.InputMessage.assistantBlocks(entry.value)
        else
          anthropic.InputMessage.userBlocks(entry.value),
    ];
  }

  static Future<LLMResponse> _generateAnthropic(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async {
    final client = _getAnthropicClient(config);

    final systemParts = <String>[];
    if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
      systemParts.add(systemPrompt.trim());
    }
    for (final msg in messages) {
      if (msg.role == ChatRole.system && msg.content.trim().isNotEmpty) {
        systemParts.add(msg.content.trim());
      }
    }
    final effectiveSystemPrompt =
        systemParts.isNotEmpty ? systemParts.join('\n\n') : null;

    final anthropicMsgs = _buildAnthropicMessages(messages);

    final List<anthropic.ToolDefinition> anthropicTools = [];
    if (tools.isNotEmpty && config.useNativeToolCall) {
      for (final t in sortToolsDeterministically(tools)) {
        anthropicTools.add(
          anthropic.ToolDefinition.custom(
            anthropic.Tool(
              name: t.name,
              description: t.description ?? '',
              inputSchema: anthropic.InputSchema.fromJson(
                sanitizeSchemaForLlm(t.inputSchema),
              ),
            ),
          ),
        );
      }
    }

    final model = config.model.trim().isNotEmpty
        ? config.model.trim()
        : 'claude-sonnet-4-6';
    final thinking = _buildAnthropicThinkingConfig(config);
    final thinkingEnabled =
        config.thinking &&
        _normalizedReasoningEffort(config)?.toLowerCase() != 'none';
    final omitSampling =
        thinkingEnabled || _anthropicDeprecatesSampling(model);
    final double? effectiveTemp =
        (!omitSampling && config.topP == null) ? config.temperature : null;
    final double? effectiveTopP = !omitSampling ? config.topP : null;
    final int? effectiveTopK = !omitSampling ? config.topK : null;
    final outputConfig = _buildAnthropicOutputConfig(config);

    anthropic.MessageCreateRequest buildRequest({required bool includeSampling}) {
      return anthropic.MessageCreateRequest(
        model: model,
        messages: anthropicMsgs,
        system: effectiveSystemPrompt != null
            ? anthropic.SystemPrompt.text(effectiveSystemPrompt)
            : null,
        tools: anthropicTools.isNotEmpty ? anthropicTools : null,
        temperature: includeSampling ? effectiveTemp : null,
        maxTokens: config.maxTokens > 0 ? config.maxTokens : 4096,
        topP: includeSampling ? effectiveTopP : null,
        topK: includeSampling ? effectiveTopK : null,
        thinking: thinking,
        outputConfig: outputConfig,
      );
    }

    anthropic.Message response;
    try {
      response = await client.messages.create(
        buildRequest(includeSampling: true),
      );
    } catch (e) {
      final hadSampling =
          effectiveTemp != null || effectiveTopP != null || effectiveTopK != null;
      if (hadSampling && _isAnthropicSamplingDeprecatedError(e)) {
        response = await client.messages.create(
          buildRequest(includeSampling: false),
        );
      } else {
        rethrow;
      }
    }

    final textBuffer = StringBuffer();
    final toolCalls = <LLMToolCall>[];
    bool hadReasoning = false;

    for (final block in response.content) {
      if (block is anthropic.TextBlock) {
        textBuffer.write(block.text);
      } else if (block is anthropic.ToolUseBlock) {
        toolCalls.add(
          LLMToolCall(id: block.id, name: block.name, arguments: block.input),
        );
      } else if (block is anthropic.ThinkingBlock ||
          block is anthropic.RedactedThinkingBlock) {
        hadReasoning = true;
      }
    }

    final finishReason = _normalizeFinishReason(
      response.stopReasonValue ?? response.stopReason?.value,
    );

    return LLMResponse(
      text: textBuffer.toString(),
      toolCalls: toolCalls,
      finishReason: finishReason,
      hadReasoning: hadReasoning,
    );
  }

  static Stream<LLMStreamChunk> _streamAnthropic(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async* {
    final client = _getAnthropicClient(config);

    final systemParts = <String>[];
    if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
      systemParts.add(systemPrompt.trim());
    }
    for (final msg in messages) {
      if (msg.role == ChatRole.system && msg.content.trim().isNotEmpty) {
        systemParts.add(msg.content.trim());
      }
    }
    final effectiveSystemPrompt =
        systemParts.isNotEmpty ? systemParts.join('\n\n') : null;

    final anthropicMsgs = _buildAnthropicMessages(messages);

    final List<anthropic.ToolDefinition> anthropicTools = [];
    if (tools.isNotEmpty && config.useNativeToolCall) {
      for (final t in sortToolsDeterministically(tools)) {
        anthropicTools.add(
          anthropic.ToolDefinition.custom(
            anthropic.Tool(
              name: t.name,
              description: t.description ?? '',
              inputSchema: anthropic.InputSchema.fromJson(
                sanitizeSchemaForLlm(t.inputSchema),
              ),
            ),
          ),
        );
      }
    }

    final model = config.model.trim().isNotEmpty
        ? config.model.trim()
        : 'claude-sonnet-4-6';
    final thinking = _buildAnthropicThinkingConfig(config);
    final thinkingEnabled =
        config.thinking &&
        _normalizedReasoningEffort(config)?.toLowerCase() != 'none';
    final omitSampling =
        thinkingEnabled || _anthropicDeprecatesSampling(model);
    final double? effectiveTemp =
        (!omitSampling && config.topP == null) ? config.temperature : null;
    final double? effectiveTopP = !omitSampling ? config.topP : null;
    final int? effectiveTopK = !omitSampling ? config.topK : null;
    final outputConfig = _buildAnthropicOutputConfig(config);
    final hadSampling =
        effectiveTemp != null || effectiveTopP != null || effectiveTopK != null;

    anthropic.MessageCreateRequest buildRequest({required bool includeSampling}) {
      return anthropic.MessageCreateRequest(
        model: model,
        messages: anthropicMsgs,
        system: effectiveSystemPrompt != null
            ? anthropic.SystemPrompt.text(effectiveSystemPrompt)
            : null,
        tools: anthropicTools.isNotEmpty ? anthropicTools : null,
        temperature: includeSampling ? effectiveTemp : null,
        maxTokens: config.maxTokens > 0 ? config.maxTokens : 4096,
        topP: includeSampling ? effectiveTopP : null,
        topK: includeSampling ? effectiveTopK : null,
        thinking: thinking,
        outputConfig: outputConfig,
      );
    }

    final textBuffer = StringBuffer();
    final Map<int, Map<String, dynamic>> toolCallAccumulators = {};
    String? lastStopReason;
    bool sawThinking = false;
    DateTime? lastHeartbeatAt;
    const heartbeatInterval = Duration(seconds: 5);

    for (var attempt = 0; attempt < 2; attempt++) {
      final includeSampling = attempt == 0;
      var emittedAnyChunk = false;
      lastStopReason = null;
      sawThinking = false;
      try {
        final stream = client.messages.createStream(
          buildRequest(includeSampling: includeSampling),
        );

        await for (final event in stream) {
          if (event is anthropic.ContentBlockStartEvent) {
            final block = event.contentBlock;
            if (block is anthropic.ToolUseBlock) {
              toolCallAccumulators[event.index] = {
                'id': block.id,
                'name': block.name,
                'arguments': StringBuffer(),
              };
            } else if (block is anthropic.ThinkingBlock ||
                block is anthropic.RedactedThinkingBlock) {
              sawThinking = true;
            }
          } else if (event is anthropic.ContentBlockDeltaEvent) {
            final delta = event.delta;
            if (delta is anthropic.TextDelta) {
              emittedAnyChunk = true;
              textBuffer.write(delta.text);
              yield LLMStreamChunk(textDelta: delta.text);
            } else if (delta is anthropic.ThinkingDelta) {
              sawThinking = true;
              final now = DateTime.now();
              if (lastHeartbeatAt == null ||
                  now.difference(lastHeartbeatAt) >= heartbeatInterval) {
                lastHeartbeatAt = now;
                emittedAnyChunk = true;
                yield const LLMStreamChunk(
                  textDelta: '',
                  statusMessage: 'Model reasoning...',
                );
              }
            } else if (delta is anthropic.InputJsonDelta) {
              final acc = toolCallAccumulators[event.index];
              if (acc != null) {
                (acc['arguments'] as StringBuffer).write(delta.partialJson);
              }
            }
          } else if (event is anthropic.MessageDeltaEvent) {
            final reason = _normalizeFinishReason(
              event.delta.stopReasonValue ?? event.delta.stopReason?.value,
            );
            if (reason != null) {
              lastStopReason = reason;
            }
          }
        }
        break;
      } catch (e) {
        if (attempt == 0 &&
            hadSampling &&
            !emittedAnyChunk &&
            _isAnthropicSamplingDeprecatedError(e)) {
          continue;
        }
        rethrow;
      }
    }

    final toolCalls = <LLMToolCall>[];
    for (final acc in toolCallAccumulators.values) {
      final id = acc['id'] as String;
      final name = acc['name'] as String;
      final argsStr = (acc['arguments'] as StringBuffer).toString();
      final args = _decodeToolArguments(argsStr);
      if (name.isNotEmpty) {
        toolCalls.add(LLMToolCall(id: id, name: name, arguments: args));
      }
    }

    yield LLMStreamChunk(
      textDelta: '',
      isDone: true,
      finalResponse: LLMResponse(
        text: textBuffer.toString(),
        toolCalls: toolCalls,
        finishReason: lastStopReason,
        hadReasoning: sawThinking,
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 3. Gemini Adapter
  // ═══════════════════════════════════════════════════════════════
  static LLMUsage? _mapGeminiUsage(gemini.UsageMetadata? meta) {
    if (meta == null) return null;
    final promptTokens = meta.promptTokenCount ?? 0;
    final completionTokens =
        (meta.candidatesTokenCount ?? 0) + (meta.thoughtsTokenCount ?? 0);
    final totalTokens =
        meta.totalTokenCount ?? (promptTokens + completionTokens);
    return LLMUsage(
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
    );
  }

  static gemini.GenerateContentRequest _buildGeminiRequest(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) {
    final List<gemini.Tool> geminiTools = [];
    if (tools.isNotEmpty && config.useNativeToolCall) {
      final declarations = <gemini.FunctionDeclaration>[];
      for (final t in sortToolsDeterministically(tools)) {
        declarations.add(
          gemini.FunctionDeclaration(
            name: t.name,
            description: t.description ?? '',
            parameters: _sanitizeGeminiToolParameters(t.inputSchema),
          ),
        );
      }
      geminiTools.add(gemini.Tool(functionDeclarations: declarations));
    }

    final List<MapEntry<String, List<gemini.Part>>> grouped = [];
    final List<String> lastModelFunctionNames = [];
    int geminiToolResponseIndex = 0;

    final systemParts = <String>[];
    if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
      systemParts.add(systemPrompt.trim());
    }
    for (final msg in messages) {
      if (msg.role == ChatRole.system && msg.content.trim().isNotEmpty) {
        systemParts.add(msg.content.trim());
      }
    }
    final effectiveSystemPrompt =
        systemParts.isNotEmpty ? systemParts.join('\n\n') : null;

    for (final msg in messages) {
      if (msg.role == ChatRole.system) continue;

      final String geminiRole;
      final List<gemini.Part> parts = [];

      switch (msg.role) {
        case ChatRole.user:
          lastModelFunctionNames.clear();
          geminiToolResponseIndex = 0;
          geminiRole = 'user';
          final addedImageB64 = <String>{};
          bool hasTextPart = false;
          if (msg.parts != null && msg.parts!.isNotEmpty) {
            for (final part in msg.parts!) {
              if (part is TextPart && part.text.isNotEmpty) {
                hasTextPart = true;
                parts.add(gemini.Part.text(part.text));
              } else if (part is ImagePart) {
                final imgBytes = part.resolvedBytes;
                if (imgBytes != null && imgBytes.isNotEmpty) {
                  final b64 = base64Encode(imgBytes);
                  if (addedImageB64.add(b64)) {
                    final mime = _resolveImageMimeType(
                      imgBytes,
                      null,
                      part.mimeType,
                    );
                    parts.add(gemini.Part.bytes(imgBytes, mime));
                  }
                }
              } else if (part is DocumentPart) {
                if (part.textContent != null && part.textContent!.isNotEmpty) {
                  parts.add(
                    gemini.Part.text(
                      '[Document: ${part.fileName}]\n${part.textContent}',
                    ),
                  );
                }
              } else if (part is AudioPart) {
                final audioBytes = part.resolvedBytes;
                if (audioBytes != null && audioBytes.isNotEmpty) {
                  parts.add(gemini.Part.bytes(audioBytes, part.mimeType));
                }
              }
            }
          }
          if (!hasTextPart && msg.content.isNotEmpty) {
            parts.insert(0, gemini.Part.text(msg.content));
          }
          if (msg.attachments != null) {
            for (final att in msg.attachments!) {
              if (att.bytes != null &&
                  att.bytes!.isNotEmpty &&
                  att.mimeType.toLowerCase().startsWith('image/')) {
                final b64 = base64Encode(att.bytes!);
                if (addedImageB64.add(b64)) {
                  final mime = _resolveImageMimeType(
                    att.bytes,
                    null,
                    att.mimeType,
                  );
                  parts.add(gemini.Part.bytes(att.bytes!, mime));
                }
              }
            }
          }
        case ChatRole.assistant:
          geminiRole = 'model';
          if (msg.type == MessageType.toolCall) {
            final fName = msg.toolName ?? 'tool';
            lastModelFunctionNames.add(fName);
            final isFirstModelPart =
                grouped.isEmpty || grouped.last.key != 'model';
            parts.add(
              gemini.FunctionCallPart(
                gemini.FunctionCall(name: fName, args: msg.toolArguments),
                thoughtSignature: _decodeGeminiThoughtSignature(
                  msg.thoughtSignature,
                  isFirstModelPart: isFirstModelPart,
                ),
              ),
            );
          } else {
            if (msg.content.isNotEmpty) {
              parts.add(gemini.Part.text(msg.content));
            }
          }
        case ChatRole.tool:
          geminiRole = 'user';
          final fName = (msg.toolName != null && msg.toolName!.isNotEmpty)
              ? msg.toolName!
              : (geminiToolResponseIndex < lastModelFunctionNames.length
                  ? lastModelFunctionNames[geminiToolResponseIndex]
                  : 'tool');
          geminiToolResponseIndex++;
          parts.add(
            gemini.Part.functionResponse(fName, {
              'content': msg.content,
            }),
          );
        default:
          continue;
      }

      if (parts.isEmpty) continue;

      if (grouped.isNotEmpty && grouped.last.key == geminiRole) {
        grouped.last.value.addAll(parts);
      } else {
        grouped.add(MapEntry(geminiRole, parts));
      }
    }

    final contentList = [
      for (final entry in grouped)
        gemini.Content(role: entry.key, parts: entry.value),
    ];

    return gemini.GenerateContentRequest(
      contents: contentList,
      tools: geminiTools.isNotEmpty ? geminiTools : null,
      systemInstruction: effectiveSystemPrompt != null
          ? gemini.Content(parts: [gemini.Part.text(effectiveSystemPrompt)])
          : null,
      generationConfig: gemini.GenerationConfig(
        temperature: config.temperature,
        maxOutputTokens: config.maxTokens > 0 ? config.maxTokens : null,
        topP: config.topP,
        topK: config.topK,
        seed: config.seed,
        candidateCount: 1,
        thinkingConfig: _buildGeminiThinkingConfig(config),
      ),
    );
  }

  static List<int>? _decodeGeminiThoughtSignature(
    String? rawSig, {
    required bool isFirstModelPart,
  }) {
    final trimmed = rawSig?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      try {
        return base64Decode(trimmed);
      } catch (_) {
        return utf8.encode(trimmed);
      }
    }
    if (isFirstModelPart) {
      return utf8.encode('skip_thought_signature_validator');
    }
    return null;
  }

  static List<LLMToolCall> _extractGeminiToolCalls(
    gemini.GenerateContentResponse response,
  ) {
    final toolCalls = <LLMToolCall>[];
    for (final part
        in response.allParts.whereType<gemini.FunctionCallPart>()) {
      final fc = part.functionCall;
      final rawSig = part.thoughtSignature;
      final encodedSig =
          (rawSig != null && rawSig.isNotEmpty) ? base64Encode(rawSig) : null;
      toolCalls.add(
        LLMToolCall(
          id: 'call_${fc.name}_${_uuid.v4()}',
          name: fc.name,
          arguments: Map<String, dynamic>.from(fc.args ?? {}),
          thoughtSignature: encodedSig,
        ),
      );
    }
    return toolCalls;
  }

  static bool _isGeminiTransientError(Object error) {
    return error is gemini.ApiException &&
        (error.statusCode == 503 || error.statusCode == 429);
  }

  static Future<LLMResponse> _generateGemini(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async {
    final client = _getGeminiClient(config);
    final model = _normalizeGeminiModel(config.model);
    final request = _buildGeminiRequest(config, messages, tools, systemPrompt);

    late gemini.GenerateContentResponse response;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        response = await client.models.generateContent(
          model: model,
          request: request,
        );
        break;
      } catch (e) {
        if (attempt < 2 && _isGeminiTransientError(e)) {
          final delay = geminiTransientRetryDelay * (1 << attempt);
          if (delay > Duration.zero) {
            await Future<void>.delayed(delay);
          }
          continue;
        }
        rethrow;
      }
    }

    final text = response.text ?? '';
    final toolCalls = _extractGeminiToolCalls(response);
    final rawFinish = response.candidates?.firstOrNull?.finishReason;
    final finishReason =
        (rawFinish != null && rawFinish != gemini.FinishReason.unspecified)
        ? _normalizeFinishReason(gemini.finishReasonToString(rawFinish))
        : null;
    final hadReasoning =
        response.allParts.any((p) => p is gemini.TextPart && p.thought == true) ||
        (response.usageMetadata?.thoughtsTokenCount ?? 0) > 0;

    return LLMResponse(
      text: text,
      toolCalls: toolCalls,
      usage: _mapGeminiUsage(response.usageMetadata),
      finishReason: finishReason,
      hadReasoning: hadReasoning,
    );
  }

  static gemini.Schema? _sanitizeGeminiToolParameters(
    Map<String, dynamic>? schema,
  ) {
    if (schema == null) return null;
    final sanitized = _sanitizeGeminiSchema(schema);
    if (sanitized.type == gemini.SchemaType.object &&
        (sanitized.properties == null || sanitized.properties!.isEmpty)) {
      return null;
    }
    return sanitized;
  }

  static gemini.Schema _sanitizeGeminiSchema(Map<String, dynamic>? schema) {
    if (schema == null) {
      return const gemini.Schema(type: gemini.SchemaType.string);
    }
    final typeStr = (schema['type'] ?? 'string').toString().toLowerCase();

    final desc = schema['description'] as String?;
    final properties = schema['properties'] as Map?;
    final requiredProps = (schema['required'] as List?)?.cast<String>() ?? [];
    final rawEnum = schema['enum'] as List?;
    final enumValues = rawEnum
        ?.map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    switch (typeStr) {
      case 'object':
        final propsMap = <String, gemini.Schema>{};
        if (properties != null) {
          for (final entry in properties.entries) {
            if (entry.value is Map) {
              propsMap[entry.key.toString()] = _sanitizeGeminiSchema(
                Map<String, dynamic>.from(entry.value as Map),
              );
            }
          }
        }
        return gemini.Schema(
          type: gemini.SchemaType.object,
          description: desc,
          properties: propsMap.isNotEmpty ? propsMap : null,
          required: requiredProps.isNotEmpty ? requiredProps : null,
        );
      case 'array':
        final items = schema['items'];
        final itemsSchema = items is Map
            ? _sanitizeGeminiSchema(Map<String, dynamic>.from(items))
            : const gemini.Schema(type: gemini.SchemaType.string);
        return gemini.Schema(
          type: gemini.SchemaType.array,
          description: desc,
          items: itemsSchema,
        );
      case 'integer':
        return gemini.Schema(
          type: gemini.SchemaType.integer,
          description: desc,
        );
      case 'number':
        return gemini.Schema(type: gemini.SchemaType.number, description: desc);
      case 'boolean':
        return gemini.Schema(
          type: gemini.SchemaType.boolean,
          description: desc,
        );
      default:
        return gemini.Schema(
          type: gemini.SchemaType.string,
          description: desc,
          enumValues: enumValues != null && enumValues.isNotEmpty
              ? enumValues
              : null,
        );
    }
  }

  static Stream<LLMStreamChunk> _streamGemini(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async* {
    final client = _getGeminiClient(config);
    final model = _normalizeGeminiModel(config.model);
    final request = _buildGeminiRequest(config, messages, tools, systemPrompt);

    final textBuffer = StringBuffer();
    final toolCalls = <LLMToolCall>[];
    LLMUsage? latestUsage;
    String? lastFinishReason;
    bool sawThought = false;
    DateTime? lastHeartbeatAt;
    const heartbeatInterval = Duration(seconds: 5);

    for (var attempt = 0; attempt < 3; attempt++) {
      var emittedAnyChunk = false;
      lastFinishReason = null;
      sawThought = false;
      try {
        final stream = client.models.streamGenerateContent(
          model: model,
          request: request,
        );

        await for (final response in stream) {
          if (response.usageMetadata != null) {
            latestUsage = _mapGeminiUsage(response.usageMetadata);
            if ((response.usageMetadata!.thoughtsTokenCount ?? 0) > 0) {
              sawThought = true;
            }
          }
          final rawFinish = response.candidates?.firstOrNull?.finishReason;
          if (rawFinish != null && rawFinish != gemini.FinishReason.unspecified) {
            lastFinishReason = _normalizeFinishReason(
              gemini.finishReasonToString(rawFinish),
            );
          }

          final hasThoughtPart = response.allParts.any(
            (p) => p is gemini.TextPart && p.thought == true,
          );
          if (hasThoughtPart) {
            sawThought = true;
          }

          final text = response.text;
          if (text != null && text.isNotEmpty) {
            emittedAnyChunk = true;
            textBuffer.write(text);
            yield LLMStreamChunk(textDelta: text);
          } else if (hasThoughtPart) {
            final now = DateTime.now();
            if (lastHeartbeatAt == null ||
                now.difference(lastHeartbeatAt) >= heartbeatInterval) {
              lastHeartbeatAt = now;
              emittedAnyChunk = true;
              yield const LLMStreamChunk(
                textDelta: '',
                statusMessage: 'Model reasoning...',
              );
            }
          }

          final extractedCalls = _extractGeminiToolCalls(response);
          if (extractedCalls.isNotEmpty) {
            toolCalls.addAll(extractedCalls);
          }
        }
        break;
      } catch (e) {
        if (attempt < 2 && !emittedAnyChunk && _isGeminiTransientError(e)) {
          textBuffer.clear();
          toolCalls.clear();
          final delay = geminiTransientRetryDelay * (1 << attempt);
          if (delay > Duration.zero) {
            await Future<void>.delayed(delay);
          }
          continue;
        }
        rethrow;
      }
    }

    yield LLMStreamChunk(
      textDelta: '',
      isDone: true,
      finalResponse: LLMResponse(
        text: textBuffer.toString(),
        toolCalls: toolCalls,
        usage: latestUsage,
        finishReason: lastFinishReason,
        hadReasoning: sawThought,
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 4. Ollama Adapter
  // ═══════════════════════════════════════════════════════════════
  static List<ollama.ChatMessage> _buildOllamaChatMessages(
    List<ChatMessage> messages,
    String? systemPrompt,
  ) {
    final List<ollama.ChatMessage> ollamaMsgs = [];
    final List<String> systemParts = [];

    if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
      systemParts.add(systemPrompt.trim());
    }

    int i = 0;
    while (i < messages.length && messages[i].role == ChatRole.system) {
      final content = messages[i].content.trim();
      if (content.isNotEmpty) {
        systemParts.add(content);
      }
      i++;
    }

    if (systemParts.isNotEmpty) {
      ollamaMsgs.add(
        ollama.ChatMessage(
          role: ollama.MessageRole.system,
          content: systemParts.join('\n\n'),
        ),
      );
    }

    while (i < messages.length) {
      final msg = messages[i];
      if (msg.role == ChatRole.system) {
        if (msg.content.trim().isNotEmpty) {
          ollamaMsgs.add(
            ollama.ChatMessage(
              role: ollama.MessageRole.user,
              content: '[System Notice]: ${msg.content.trim()}',
            ),
          );
        }
        i++;
      } else if (msg.role == ChatRole.user) {
        final List<String> images = [];
        final addedImageB64 = <String>{};
        if (msg.parts != null) {
          for (final part in msg.parts!) {
            if (part is ImagePart) {
              if (part.bytes != null) {
                final b64 = base64Encode(part.bytes!);
                if (addedImageB64.add(b64)) images.add(b64);
              } else if (part.base64 != null) {
                if (addedImageB64.add(part.base64!)) images.add(part.base64!);
              }
            }
          }
        }
        if (msg.attachments != null) {
          for (final att in msg.attachments!) {
            if (att.bytes != null &&
                att.mimeType.toLowerCase().startsWith('image/')) {
              final b64 = base64Encode(att.bytes!);
              if (addedImageB64.add(b64)) images.add(b64);
            }
          }
        }
        ollamaMsgs.add(
          ollama.ChatMessage(
            role: ollama.MessageRole.user,
            content: msg.content,
            images: images.isNotEmpty ? images : null,
          ),
        );
        i++;
      } else if (msg.role == ChatRole.tool) {
        final toolResults = <ChatMessage>[];
        while (i < messages.length && messages[i].role == ChatRole.tool) {
          toolResults.add(messages[i]);
          i++;
        }

        ollama.ChatMessage? lastAssistant;
        for (int k = ollamaMsgs.length - 1; k >= 0; k--) {
          final m = ollamaMsgs[k];
          if (m.role == ollama.MessageRole.assistant) {
            lastAssistant = m;
            break;
          }
          if (m.role != ollama.MessageRole.tool) break;
        }

        if (lastAssistant == null ||
            lastAssistant.toolCalls == null ||
            lastAssistant.toolCalls!.isEmpty) {
          final syntheticCalls = toolResults
              .map(
                (t) => ollama.ToolCall(
                  function: ollama.ToolCallFunction(
                    name: t.toolName ?? 'tool',
                    arguments: t.toolArguments ?? {},
                  ),
                ),
              )
              .toList();
          ollamaMsgs.add(
            ollama.ChatMessage(
              role: ollama.MessageRole.assistant,
              content: '',
              toolCalls: syntheticCalls,
            ),
          );
        }

        for (final t in toolResults) {
          ollamaMsgs.add(
            ollama.ChatMessage(
              role: ollama.MessageRole.tool,
              content: t.content.isNotEmpty ? t.content : '(empty result)',
            ),
          );
        }
      } else if (msg.role == ChatRole.assistant) {
        final textParts = <String>[];
        final toolCalls = <ollama.ToolCall>[];

        while (i < messages.length && messages[i].role == ChatRole.assistant) {
          final aMsg = messages[i];
          if (aMsg.type == MessageType.toolCall && aMsg.toolName != null) {
            toolCalls.add(
              ollama.ToolCall(
                function: ollama.ToolCallFunction(
                  name: aMsg.toolName!,
                  arguments: aMsg.toolArguments ?? {},
                ),
              ),
            );
          } else if (aMsg.content.isNotEmpty) {
            textParts.add(aMsg.content);
          }
          i++;
        }

        final combinedText = textParts.join('\n');
        ollamaMsgs.add(
          ollama.ChatMessage(
            role: ollama.MessageRole.assistant,
            content: combinedText,
            toolCalls: toolCalls.isNotEmpty ? toolCalls : null,
          ),
        );
      } else {
        i++;
      }
    }

    return ollamaMsgs;
  }

  static Future<LLMResponse> _generateOllama(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async {
    final headers = <String, String>{};
    if (config.apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${config.apiKey.trim()}';
    }
    final baseUrl = config.baseUrl.trim().isNotEmpty
        ? config.baseUrl
        : 'http://localhost:11434/api';
    final cacheKey =
        'ollama_${config.apiKey}_${baseUrl}_${config.timeout.inSeconds}';
    final client = _getOrCreateClient(
      key: cacheKey,
      create: () => ollama.OllamaClient(
        config: ollama.OllamaConfig(
          baseUrl: baseUrl,
          defaultHeaders: headers,
          timeout: config.timeout,
        ),
        httpClient: httpClientFactory?.call(),
      ),
    );

    final ollamaMsgs = _buildOllamaChatMessages(messages, systemPrompt);

    final List<ollama.ToolDefinition> ollamaTools = [];
    if (tools.isNotEmpty && config.useNativeToolCall) {
      for (final t in sortToolsDeterministically(tools)) {
        ollamaTools.add(
          ollama.ToolDefinition(
            function: ollama.ToolFunction(
              name: t.name,
              description: t.description ?? '',
              parameters: sanitizeSchemaForLlm(t.inputSchema),
            ),
          ),
        );
      }
    }

    final response = await client.chat.create(
      request: ollama.ChatRequest(
        model: config.model,
        messages: ollamaMsgs,
        tools: ollamaTools.isNotEmpty ? ollamaTools : null,
        think: _buildOllamaThinkValue(config),
        options: ollama.ModelOptions(
          temperature: config.temperature,
          numPredict: config.maxTokens > 0 ? config.maxTokens : null,
          seed: config.seed,
          topP: config.topP,
          topK: config.topK,
          repeatPenalty: config.repeatPenalty,
        ),
      ),
    );

    final answer = response.message?.content ?? '';
    final toolCalls = <LLMToolCall>[];

    if (response.message?.toolCalls != null &&
        response.message!.toolCalls!.isNotEmpty) {
      for (final tc in response.message!.toolCalls!) {
        final name = tc.function?.name ?? '';
        final args = tc.function?.arguments ?? {};
        toolCalls.add(
          LLMToolCall(
            id: 'call_${name}_${_uuid.v4()}',
            name: name,
            arguments: args,
          ),
        );
      }
    }

    final finishReason = response.doneReason != null
        ? _normalizeFinishReason(ollama.doneReasonToString(response.doneReason!))
        : null;
    final hadReasoning = response.message?.thinking?.isNotEmpty ?? false;

    return LLMResponse(
      text: answer,
      toolCalls: toolCalls,
      finishReason: finishReason,
      hadReasoning: hadReasoning,
    );
  }

  static Stream<LLMStreamChunk> _streamOllama(
    LlmConfig config,
    List<ChatMessage> messages,
    List<MCPTool> tools,
    String? systemPrompt,
  ) async* {
    final headers = <String, String>{};
    if (config.apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${config.apiKey.trim()}';
    }
    final baseUrl = config.baseUrl.trim().isNotEmpty
        ? config.baseUrl
        : 'http://localhost:11434/api';
    final cacheKey =
        'ollama_${config.apiKey}_${baseUrl}_${config.timeout.inSeconds}';
    final client = _getOrCreateClient(
      key: cacheKey,
      create: () => ollama.OllamaClient(
        config: ollama.OllamaConfig(
          baseUrl: baseUrl,
          defaultHeaders: headers,
          timeout: config.timeout,
        ),
        httpClient: httpClientFactory?.call(),
      ),
    );

    final ollamaMsgs = _buildOllamaChatMessages(messages, systemPrompt);

    final List<ollama.ToolDefinition> ollamaTools = [];
    if (tools.isNotEmpty && config.useNativeToolCall) {
      for (final t in sortToolsDeterministically(tools)) {
        ollamaTools.add(
          ollama.ToolDefinition(
            function: ollama.ToolFunction(
              name: t.name,
              description: t.description ?? '',
              parameters: sanitizeSchemaForLlm(t.inputSchema),
            ),
          ),
        );
      }
    }

    final stream = client.chat.createStream(
      request: ollama.ChatRequest(
        model: config.model,
        messages: ollamaMsgs,
        tools: ollamaTools.isNotEmpty ? ollamaTools : null,
        think: _buildOllamaThinkValue(config),
        options: ollama.ModelOptions(
          temperature: config.temperature,
          numPredict: config.maxTokens > 0 ? config.maxTokens : null,
          seed: config.seed,
          topP: config.topP,
          topK: config.topK,
          repeatPenalty: config.repeatPenalty,
        ),
      ),
    );

    final textBuffer = StringBuffer();
    final toolCalls = <LLMToolCall>[];
    String? lastDoneReason;
    bool sawThinking = false;

    await for (final event in stream) {
      if (event.doneReason != null) {
        lastDoneReason = _normalizeFinishReason(
          ollama.doneReasonToString(event.doneReason!),
        );
      }
      if (event.message?.thinking?.isNotEmpty ?? false) {
        sawThinking = true;
      }
      final content = event.message?.content;
      if (content != null && content.isNotEmpty) {
        textBuffer.write(content);
        yield LLMStreamChunk(textDelta: content);
      }

      final calls = event.message?.toolCalls;
      if (calls != null) {
        for (final tc in calls) {
          final fn = tc.function;
          if (fn != null) {
            final name = fn.name;
            final args = fn.arguments != null
                ? Map<String, dynamic>.from(fn.arguments!)
                : const <String, dynamic>{};
            toolCalls.add(
              LLMToolCall(
                id: 'call_${name}_${_uuid.v4()}',
                name: name,
                arguments: args,
              ),
            );
          }
        }
      }
    }

    yield LLMStreamChunk(
      textDelta: '',
      isDone: true,
      finalResponse: LLMResponse(
        text: textBuffer.toString(),
        toolCalls: toolCalls,
        finishReason: lastDoneReason,
        hadReasoning: sawThinking,
      ),
    );
  }

  /// Checks if [newDelta] closed a textual tool-call block in [buffer] so
  /// streaming can terminate immediately without waiting for post-call rambling.
  static bool _hasCompletedToolCallDelimiter(String buffer, String newDelta) {
    final windowLen = newDelta.length + 16;
    final tail = buffer.length > windowLen
        ? buffer.substring(buffer.length - windowLen)
        : buffer;
    final tailLower = tail.toLowerCase();

    if (tailLower.contains('</tool_call>') ||
        tailLower.contains('</tools>') ||
        tailLower.contains('<tool_call|>') ||
        tailLower.contains('<|tool_call|>')) {
      return true;
    }
    if (RegExp(r'\}\s*\)').hasMatch(tail) &&
        RegExp(r'\[tool[\s_-]?call\]', caseSensitive: false).hasMatch(buffer)) {
      return true;
    }
    if (tail.contains('```')) {
      final fenceCount = '```'.allMatches(buffer).length;
      if (fenceCount >= 2 && fenceCount.isEven) {
        return true;
      }
    }
    return false;
  }

  /// Attempts to decode a JSON object string (including double-encoded JSON
  /// strings). Returns `null` if [raw] does not decode to a JSON object.
  static Map<String, dynamic>? _tryDecodeToolObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      dynamic decoded = jsonDecode(trimmed);
      if (decoded is String) {
        decoded = jsonDecode(decoded);
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  /// Safely decodes OpenAI/llama.cpp `function.arguments` strings, handling
  /// empty strings and double-encoded JSON strings (a JSON string whose decoded
  /// value is another JSON string).
  static Map<String, dynamic> _decodeToolArguments(String raw) {
    return _tryDecodeToolObject(raw) ?? {};
  }

  /// Strictly extracts textual tool calls emitted by local `llama.cpp` models
  /// (Qwen2.5-Coder fenced JSON, `<tool_call>`/`<tools>` JSON or OmniCoder XML
  /// `<function=NAME><parameter=KEY>VALUE</parameter></function>`, Gemma4
  /// `<|tool_call>call:NAME{...}<tool_call|>`, `[tool call] NAME({...})`,
  /// or bare JSON objects) when native `tool_calls` are empty.
  ///
  /// Only accepts calls whose `name` matches an available tool in [tools] and
  /// whose arguments decode to a JSON object (`Map<String, dynamic>`). Strips
  /// matched tool-call spans from [cleanedText].
  static ({List<LLMToolCall> toolCalls, String cleanedText})
      extractTextualToolCalls(String text, List<MCPTool> tools) {
    if (tools.isEmpty || text.trim().isEmpty) {
      return (toolCalls: const [], cleanedText: text);
    }

    final toolsByName = <String, MCPTool>{
      for (final t in tools) t.name: t,
    };
    final extracted = <LLMToolCall>[];
    final spans = <({int start, int end})>[];

    bool overlaps(int start, int end) {
      for (final s in spans) {
        if (start < s.end && end > s.start) return true;
      }
      return false;
    }

    // 1. <tool_call>...</tool_call> or <tools>...</tools>
    final tagRegex = RegExp(
      r'<(tool_call|tools)\b[^>]*>([\s\S]*?)</\1>',
      caseSensitive: false,
    );
    for (final m in tagRegex.allMatches(text)) {
      if (overlaps(m.start, m.end)) continue;
      final body = m.group(2) ?? '';
      final xmlCalls = _parseXmlToolCalls(body, toolsByName);
      if (xmlCalls.isNotEmpty) {
        extracted.addAll(xmlCalls);
        spans.add((start: m.start, end: m.end));
        continue;
      }

      final strippedBody = _stripMarkdownFence(body.trim());
      final jsonCalls = _parseJsonPayloadCalls(strippedBody, toolsByName);
      if (jsonCalls.isNotEmpty) {
        extracted.addAll(jsonCalls);
        spans.add((start: m.start, end: m.end));
      }
    }

    // 2. Gemma4 <|tool_call>call:NAME{...}<tool_call|>
    final gemmaStartRegex = RegExp(r'<\|tool_call>call:([A-Za-z0-9_.:-]+)\s*');
    int scanPos = 0;
    while (scanPos < text.length) {
      final gm = gemmaStartRegex.firstMatch(text.substring(scanPos));
      if (gm == null) break;
      final matchStart = scanPos + gm.start;
      final name = gm.group(1)!.trim();
      final afterNamePos = scanPos + gm.end;
      if (afterNamePos < text.length && text[afterNamePos] == '{') {
        final braceEnd = _findBalancedBraceEnd(text, afterNamePos);
        if (braceEnd > afterNamePos) {
          final tailSlice = text.substring(braceEnd);
          final closeMatch =
              RegExp(r'^\s*(?:<tool_call\|>|<\|tool_call\|>)').firstMatch(tailSlice);
          if (closeMatch != null) {
            final matchEnd = braceEnd + closeMatch.end;
            if (!overlaps(matchStart, matchEnd) &&
                toolsByName.containsKey(name)) {
              final rawBrace = text.substring(afterNamePos, braceEnd);
              final args = _parseGemma4ObjectArgs(rawBrace);
              if (args != null) {
                extracted.add(
                  LLMToolCall(
                    id: 'call_${name}_${_uuid.v4()}',
                    name: name,
                    arguments: args,
                  ),
                );
                spans.add((start: matchStart, end: matchEnd));
                scanPos = matchEnd;
                continue;
              }
            }
          }
        }
      }
      scanPos = afterNamePos;
    }

    // 2b. Bracketed `[tool call] NAME({...})` textual tool calls
    final bracketStartRegex = RegExp(
      r'\[tool[\s_-]?call\]\s*:?\s*([A-Za-z0-9_.:-]+)\s*\(\s*',
      caseSensitive: false,
    );
    int bracketScanPos = 0;
    while (bracketScanPos < text.length) {
      final bm = bracketStartRegex.firstMatch(text.substring(bracketScanPos));
      if (bm == null) break;
      final matchStart = bracketScanPos + bm.start;
      final name = bm.group(1)!.trim();
      final afterOpenParenPos = bracketScanPos + bm.end;
      if (afterOpenParenPos < text.length && text[afterOpenParenPos] == '{') {
        final braceEnd = _findBalancedBraceEnd(text, afterOpenParenPos);
        if (braceEnd > afterOpenParenPos) {
          final tailSlice = text.substring(braceEnd);
          final closeMatch = RegExp(r'^\s*\)').firstMatch(tailSlice);
          if (closeMatch != null) {
            final matchEnd = braceEnd + closeMatch.end;
            if (!overlaps(matchStart, matchEnd) &&
                toolsByName.containsKey(name)) {
              final rawBrace = text.substring(afterOpenParenPos, braceEnd);
              final args = _tryDecodeToolObject(rawBrace);
              if (args != null) {
                extracted.add(
                  LLMToolCall(
                    id: 'call_${name}_${_uuid.v4()}',
                    name: name,
                    arguments: args,
                  ),
                );
                spans.add((start: matchStart, end: matchEnd));
                bracketScanPos = matchEnd;
                continue;
              }
            }
          }
        }
      }
      bracketScanPos = afterOpenParenPos;
    }

    // 3. Markdown fenced code blocks (```json ... ``` or ``` ... ```)
    final fenceRegex = RegExp(
      r'```(?:json)?\s*\r?\n?([\s\S]*?)```',
      caseSensitive: false,
    );
    for (final fm in fenceRegex.allMatches(text)) {
      if (overlaps(fm.start, fm.end)) continue;
      final body = (fm.group(1) ?? '').trim();
      final calls = _parseJsonPayloadCalls(body, toolsByName);
      if (calls.isNotEmpty) {
        extracted.addAll(calls);
        spans.add((start: fm.start, end: fm.end));
      }
    }

    // 4. Bare JSON objects containing "name" outside matched spans
    int idx = 0;
    while (idx < text.length) {
      final braceStart = text.indexOf('{', idx);
      if (braceStart < 0) break;
      final braceEnd = _findBalancedBraceEnd(text, braceStart);
      if (braceEnd < 0) break;
      if (overlaps(braceStart, braceEnd)) {
        idx = braceStart + 1;
        continue;
      }
      final candidate = text.substring(braceStart, braceEnd);
      if (candidate.contains('"name"')) {
        final calls = _parseJsonPayloadCalls(candidate, toolsByName);
        if (calls.isNotEmpty) {
          extracted.addAll(calls);
          spans.add((start: braceStart, end: braceEnd));
          idx = braceEnd;
          continue;
        }
      }
      idx = braceStart + 1;
    }

    if (extracted.isEmpty) {
      return (toolCalls: const [], cleanedText: text);
    }

    spans.sort((a, b) => a.start.compareTo(b.start));
    final out = StringBuffer();
    int cursor = 0;
    for (final s in spans) {
      if (s.start > cursor) {
        out.write(text.substring(cursor, s.start));
      }
      if (s.end > cursor) {
        cursor = s.end;
      }
    }
    if (cursor < text.length) {
      out.write(text.substring(cursor));
    }

    final cleaned = out
        .toString()
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return (toolCalls: extracted, cleanedText: cleaned);
  }

  static String _stripMarkdownFence(String body) {
    final fenceMatch = RegExp(
      r'^```(?:json)?\s*\r?\n?([\s\S]*?)```$',
      caseSensitive: false,
    ).firstMatch(body.trim());
    return fenceMatch != null ? (fenceMatch.group(1) ?? '').trim() : body;
  }

  static List<LLMToolCall> _parseXmlToolCalls(
    String body,
    Map<String, MCPTool> toolsByName,
  ) {
    final fnRegex = RegExp(
      r'<function=([^\s>]+)>([\s\S]*?)</function>',
      caseSensitive: false,
    );
    final paramEqRegex = RegExp(
      r'<parameter=([^\s>]+)>([\s\S]*?)</parameter>',
      caseSensitive: false,
    );
    final paramAttrRegex = RegExp(
      r'''<parameter\s+name=["']([^"']+)["']\s*>([\s\S]*?)</parameter>''',
      caseSensitive: false,
    );

    final calls = <LLMToolCall>[];
    for (final fnMatch in fnRegex.allMatches(body)) {
      final name = (fnMatch.group(1) ?? '').trim();
      final tool = toolsByName[name];
      if (tool == null) continue;

      final fnBody = fnMatch.group(2) ?? '';
      final rawSchemaProps = tool.inputSchema?['properties'];
      final schemaProps = rawSchemaProps is Map
          ? Map<String, dynamic>.from(rawSchemaProps)
          : const <String, dynamic>{};

      final args = <String, dynamic>{};
      for (final pm in paramEqRegex.allMatches(fnBody)) {
        final key = (pm.group(1) ?? '').trim();
        if (key.isEmpty) continue;
        final rawVal = _trimSingleBoundaryNewline(pm.group(2) ?? '');
        args[key] = _coerceXmlParamValue(rawVal, schemaProps[key]);
      }
      for (final pm in paramAttrRegex.allMatches(fnBody)) {
        final key = (pm.group(1) ?? '').trim();
        if (key.isEmpty) continue;
        final rawVal = _trimSingleBoundaryNewline(pm.group(2) ?? '');
        args[key] = _coerceXmlParamValue(rawVal, schemaProps[key]);
      }

      calls.add(
        LLMToolCall(
          id: 'call_${name}_${_uuid.v4()}',
          name: name,
          arguments: args,
        ),
      );
    }
    return calls;
  }

  static String _trimSingleBoundaryNewline(String value) {
    var result = value;
    if (result.startsWith('\r\n')) {
      result = result.substring(2);
    } else if (result.startsWith('\n')) {
      result = result.substring(1);
    }
    if (result.endsWith('\r\n')) {
      result = result.substring(0, result.length - 2);
    } else if (result.endsWith('\n')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  static dynamic _coerceXmlParamValue(String raw, dynamic propSchema) {
    final type = propSchema is Map ? propSchema['type']?.toString() : null;
    final trimmed = raw.trim();
    switch (type) {
      case 'integer':
        return int.tryParse(trimmed) ?? raw;
      case 'number':
        return num.tryParse(trimmed) ?? raw;
      case 'boolean':
        if (trimmed == 'true') return true;
        if (trimmed == 'false') return false;
        return raw;
      case 'array':
      case 'object':
        try {
          return jsonDecode(trimmed);
        } catch (_) {
          return raw;
        }
      default:
        return raw;
    }
  }

  static List<LLMToolCall> _parseJsonPayloadCalls(
    String rawJson,
    Map<String, MCPTool> toolsByName,
  ) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return const [];
    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return const [];
    }

    final calls = <LLMToolCall>[];
    if (decoded is Map) {
      final call = _tryBuildValidatedCall(decoded, toolsByName);
      if (call != null) calls.add(call);
    } else if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          final call = _tryBuildValidatedCall(item, toolsByName);
          if (call != null) calls.add(call);
        }
      }
    }
    return calls;
  }

  static LLMToolCall? _tryBuildValidatedCall(
    Map rawMap,
    Map<String, MCPTool> toolsByName,
  ) {
    final map = Map<String, dynamic>.from(rawMap);
    final rawName = map['name'] ??
        (map['function'] is Map ? (map['function'] as Map)['name'] : null);
    final name = rawName?.toString().trim() ?? '';
    if (name.isEmpty || !toolsByName.containsKey(name)) return null;

    final hasArgsKey = map.containsKey('arguments');
    final hasParamsKey = map.containsKey('parameters');
    final dynamic rawArgs = hasArgsKey
        ? map['arguments']
        : (hasParamsKey
              ? map['parameters']
              : (map['function'] is Map
                    ? (map['function'] as Map)['arguments']
                    : null));

    Map<String, dynamic> args;
    if (rawArgs == null) {
      if (!hasArgsKey && !hasParamsKey) {
        args = {};
      } else {
        return null;
      }
    } else if (rawArgs is Map) {
      args = Map<String, dynamic>.from(rawArgs);
    } else if (rawArgs is String) {
      try {
        dynamic inner = jsonDecode(rawArgs.trim());
        if (inner is String) inner = jsonDecode(inner);
        if (inner is! Map) return null;
        args = Map<String, dynamic>.from(inner);
      } catch (_) {
        return null;
      }
    } else {
      return null;
    }

    return LLMToolCall(
      id: (map['id']?.toString().trim().isNotEmpty ?? false)
          ? map['id'].toString().trim()
          : 'call_${name}_${_uuid.v4()}',
      name: name,
      arguments: args,
    );
  }

  static int _findBalancedBraceEnd(String input, int startIndex) {
    if (startIndex < 0 || startIndex >= input.length || input[startIndex] != '{') {
      return -1;
    }
    int depth = 0;
    bool inJsonString = false;
    bool inGemmaString = false;
    bool escaped = false;

    for (int i = startIndex; i < input.length; i++) {
      if (input.startsWith('<|"|>', i) && !inJsonString) {
        inGemmaString = !inGemmaString;
        i += 4;
        continue;
      }
      if (inGemmaString) continue;

      final ch = input[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == '\\') {
        escaped = true;
        continue;
      }
      if (ch == '"') {
        inJsonString = !inJsonString;
        continue;
      }
      if (inJsonString) continue;

      if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return i + 1;
      }
    }
    return -1;
  }

  static Map<String, dynamic>? _parseGemma4ObjectArgs(String rawBrace) {
    try {
      final direct = jsonDecode(rawBrace);
      if (direct is Map) return Map<String, dynamic>.from(direct);
    } catch (_) {}

    final normalized = _normalizeGemma4Object(rawBrace);
    try {
      final decoded = jsonDecode(normalized);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  /// Converts Gemma4 `{key:<|"|>val<|"|>,count:5}` object syntax into valid JSON.
  static String _normalizeGemma4Object(String input) {
    final out = StringBuffer();
    bool inJsonString = false;
    bool inGemmaString = false;
    bool escaped = false;

    for (int i = 0; i < input.length; i++) {
      if (!inJsonString && input.startsWith('<|"|>', i)) {
        inGemmaString = !inGemmaString;
        out.write('"');
        i += 4;
        continue;
      }
      final ch = input[i];
      if (inGemmaString) {
        if (ch == '\\') {
          out.write(r'\\');
        } else if (ch == '"') {
          out.write(r'\"');
        } else if (ch == '\n') {
          out.write(r'\n');
        } else if (ch == '\r') {
          out.write(r'\r');
        } else if (ch == '\t') {
          out.write(r'\t');
        } else {
          out.write(ch);
        }
        continue;
      }

      if (inJsonString) {
        out.write(ch);
        if (escaped) {
          escaped = false;
        } else if (ch == '\\') {
          escaped = true;
        } else if (ch == '"') {
          inJsonString = false;
        }
        continue;
      }

      if (ch == '"') {
        inJsonString = true;
        out.write(ch);
        continue;
      }

      // Bare unquoted key: identifier immediately followed by ':'
      if (RegExp(r'[A-Za-z_]').hasMatch(ch)) {
        final keyStart = i;
        var j = i + 1;
        while (j < input.length && RegExp(r'[A-Za-z0-9_]').hasMatch(input[j])) {
          j++;
        }
        var k = j;
        while (k < input.length &&
            (input[k] == ' ' || input[k] == '\t' || input[k] == '\r' || input[k] == '\n')) {
          k++;
        }
        if (k < input.length && input[k] == ':') {
          out.write('"');
          out.write(input.substring(keyStart, j));
          out.write('"');
          i = j - 1;
          continue;
        }
      }

      out.write(ch);
    }
    return out.toString();
  }
}

/// HTTP client wrapper that patches requests/responses for OpenAI-compatible
/// and Mistral endpoints.
///
/// It patches:
/// - Request message ordering and formatting for Mistral (when [isMistral] is true).
/// - Missing `type: "function"` in tool calls.
/// - Empty `content: []` lists converted to null.
/// - Strips null or non-integer values from `usage.prompt_tokens_details` and
///   `usage.completion_tokens_details` (preventing FormatException/ParseException
///   in openai_dart's requireJsonInt for fields like cache_write_tokens).
/// - Both non-streaming responses and SSE streams (text/event-stream).
class _OAuthAnthropicAuthProvider implements anthropic.AuthProvider {
  _OAuthAnthropicAuthProvider({
    required this.providerConfig,
    required this.serviceResolver,
    required this.fallbackApiKey,
  });

  final OAuthProviderConfig providerConfig;
  final OAuthService Function() serviceResolver;
  final String fallbackApiKey;

  @override
  Future<anthropic.AuthCredentials> getCredentials() async {
    final token = await serviceResolver().validAccessToken(providerConfig);
    if (token != null && token.isNotEmpty) {
      return anthropic.BearerTokenCredentials(token);
    }
    if (fallbackApiKey.isNotEmpty) {
      return anthropic.ApiKeyCredentials(fallbackApiKey);
    }
    return const anthropic.NoAuthCredentials();
  }
}

class _OAuthGeminiAuthProvider implements gemini.AuthProvider {
  _OAuthGeminiAuthProvider({
    required this.providerConfig,
    required this.serviceResolver,
    required this.fallbackApiKey,
  });

  final OAuthProviderConfig providerConfig;
  final OAuthService Function() serviceResolver;
  final String fallbackApiKey;

  @override
  Future<gemini.AuthCredentials> getCredentials() async {
    final token = await serviceResolver().validAccessToken(providerConfig);
    if (token != null && token.isNotEmpty) {
      return gemini.BearerTokenCredentials(token);
    }
    if (fallbackApiKey.isNotEmpty) {
      return gemini.ApiKeyCredentials(
        fallbackApiKey,
        placement: gemini.AuthPlacement.header,
      );
    }
    return const gemini.NoAuthCredentials();
  }
}

class _EmptyOpenAiAuthProvider implements openai.AuthProvider {
  const _EmptyOpenAiAuthProvider();

  @override
  Map<String, String> getHeaders() => const {};
}

class _OpenAiCompatiblePatchClient extends http.BaseClient {
  _OpenAiCompatiblePatchClient(
    this._inner, {
    this.isMistral = false,
    this.timeout = const Duration(seconds: 180),
    this.customReasoningEffort,
    this.disableThinking = false,
    this.resolveAuthorizationHeader,
  });
  final http.Client _inner;
  final bool isMistral;
  final Duration timeout;
  final String? customReasoningEffort;
  final bool disableThinking;
  final Future<String?> Function()? resolveAuthorizationHeader;

  static bool _sanitizeUsage(Map<String, dynamic> decoded) {
    bool changed = false;
    final usage = decoded['usage'];
    if (usage is Map) {
      final promptDetails = usage['prompt_tokens_details'];
      if (promptDetails is Map) {
        final lenBefore = promptDetails.length;
        promptDetails.removeWhere((k, v) => v == null || v is! int);
        if (promptDetails.length != lenBefore) changed = true;
      }
      final completionDetails = usage['completion_tokens_details'];
      if (completionDetails is Map) {
        final lenBefore = completionDetails.length;
        completionDetails.removeWhere((k, v) => v == null || v is! int);
        if (completionDetails.length != lenBefore) changed = true;
      }
    }
    return changed;
  }

  static bool _sanitizeChoices(dynamic choices) {
    if (choices is! List) return false;
    bool changed = false;
    for (final choice in choices) {
      if (choice is! Map) continue;

      final delta = choice['delta'];
      if (delta is Map) {
        if (delta['content'] is List) {
          delta['content'] = null;
          changed = true;
        }
        final toolCalls = delta['tool_calls'];
        if (toolCalls is List) {
          for (final tc in toolCalls) {
            if (tc is Map &&
                (tc['type'] == null ||
                    tc['type'].toString().trim().isEmpty)) {
              tc['type'] = 'function';
              changed = true;
            }
          }
        }
      }

      final msg = choice['message'];
      if (msg is Map) {
        if (msg['content'] is List) {
          msg['content'] = null;
          changed = true;
        }
        final toolCalls = msg['tool_calls'];
        if (toolCalls is List) {
          for (final tc in toolCalls) {
            if (tc is Map &&
                (tc['type'] == null ||
                    tc['type'].toString().trim().isEmpty)) {
              tc['type'] = 'function';
              changed = true;
            }
          }
        }
      }
    }
    return changed;
  }

  static bool _sanitizeResponseMap(Map<String, dynamic> decoded) {
    bool changed = false;
    if (_sanitizeUsage(decoded)) changed = true;
    if (decoded.containsKey('choices') &&
        _sanitizeChoices(decoded['choices'])) {
      changed = true;
    }
    return changed;
  }

  static List<Map<String, dynamic>> _sanitizeMessagesList(
    List<dynamic> rawMessages, {
    bool isMistral = false,
  }) {
    final normalized = <Map<String, dynamic>>[];
    final leadingSystemParts = <String>[];
    bool seenNonSystem = false;

    for (final item in rawMessages) {
      if (item is! Map) continue;
      final msg = Map<String, dynamic>.from(item);
      final role = (msg['role'] ?? '').toString();

      if (role == 'system') {
        final text = _extractTextContent(msg['content']).trim();
        if (!seenNonSystem) {
          if (text.isNotEmpty) leadingSystemParts.add(text);
        } else if (text.isNotEmpty) {
          normalized.add({'role': 'user', 'content': '[System Notice]: $text'});
        }
        continue;
      }

      seenNonSystem = true;

      if (role == 'user' && isMistral) {
        final content = msg['content'];
        if (content is List) {
          msg['content'] = content.map((part) {
            if (part is! Map) return part;
            final partMap = Map<String, dynamic>.from(part);
            if (partMap['type'] == 'image_url') {
              final imageUrl = partMap['image_url'];
              if (imageUrl is Map && imageUrl['url'] is String) {
                partMap['image_url'] = imageUrl['url'];
              }
            }
            return partMap;
          }).toList();
        }
      }

      if (role == 'tool') {
        final toolCallId = (msg['tool_call_id'] ?? '').toString().trim();
        Map<String, dynamic>? lastAssistant;
        for (int k = normalized.length - 1; k >= 0; k--) {
          final s = normalized[k];
          final r = s['role']?.toString();
          if (r == 'assistant') {
            lastAssistant = s;
            break;
          }
          if (r != 'tool') {
            break;
          }
        }

        bool hasMatchingAssistantToolCall = false;
        if (lastAssistant != null) {
          final toolCalls = lastAssistant['tool_calls'];
          if (toolCalls is List) {
            hasMatchingAssistantToolCall = toolCalls.any((tc) {
              if (tc is! Map) return false;
              final tcId = (tc['id'] ?? '').toString().trim();
              return toolCallId.isEmpty ? toolCalls.isNotEmpty : tcId == toolCallId;
            });
          }
        }

        if (!hasMatchingAssistantToolCall) {
          // Orphan tool result (e.g. after compression or text-tool fallback):
          // convert into a user notice so strict Jinja templates never crash.
          final toolName = (msg['name'] ?? '').toString().trim();
          final contentText = _extractTextContent(msg['content']);
          final header = toolName.isNotEmpty
              ? '[Tool Result: $toolName]'
              : (toolCallId.isNotEmpty
                    ? '[Tool Result ($toolCallId)]'
                    : '[Tool Result]');
          normalized.add({
            'role': 'user',
            'content': contentText.isNotEmpty
                ? '$header\n$contentText'
                : header,
          });
          continue;
        }
      }

      normalized.add(msg);
    }

    // Merge consecutive 'user' messages and consecutive plain 'assistant'
    // messages (without tool_calls) to enforce strict user <-> assistant alternation.
    final alternated = <Map<String, dynamic>>[];
    if (leadingSystemParts.isNotEmpty) {
      alternated.add({
        'role': 'system',
        'content': leadingSystemParts.join('\n\n'),
      });
    }

    bool hasToolCalls(Map<String, dynamic> m) {
      final tc = m['tool_calls'];
      return tc is List && tc.isNotEmpty;
    }

    for (final msg in normalized) {
      final role = (msg['role'] ?? '').toString();
      if (alternated.isNotEmpty) {
        final prev = alternated.last;
        final prevRole = (prev['role'] ?? '').toString();

        if (role == 'user' && prevRole == 'user') {
          prev['content'] = _mergeMessageContents(prev['content'], msg['content']);
          continue;
        }
        if (role == 'assistant' &&
            prevRole == 'assistant' &&
            !hasToolCalls(prev) &&
            !hasToolCalls(msg)) {
          prev['content'] = _mergeMessageContents(prev['content'], msg['content']);
          continue;
        }
      }
      alternated.add(msg);
    }

    return alternated;
  }

  static String _extractTextContent(dynamic content) {
    if (content == null) return '';
    if (content is String) return content;
    if (content is List) {
      final buf = StringBuffer();
      for (final p in content) {
        if (p is Map && p['type'] == 'text' && p['text'] != null) {
          if (buf.isNotEmpty) buf.write('\n');
          buf.write(p['text'].toString());
        } else if (p is String) {
          if (buf.isNotEmpty) buf.write('\n');
          buf.write(p);
        }
      }
      return buf.toString();
    }
    return content.toString();
  }

  static dynamic _mergeMessageContents(dynamic a, dynamic b) {
    if (a == null) return b ?? '';
    if (b == null) return a;
    if (a is List || b is List) {
      List<dynamic> toParts(dynamic v) {
        if (v is List) return List<dynamic>.from(v);
        final s = v.toString();
        if (s.isEmpty) return const [];
        return [
          {'type': 'text', 'text': s},
        ];
      }
      return [...toParts(a), ...toParts(b)];
    }
    final sa = a.toString();
    final sb = b.toString();
    if (sa.trim().isEmpty) return sb;
    if (sb.trim().isEmpty) return sa;
    return '$sa\n\n$sb';
  }

  Map<String, dynamic> _sanitizeOpenAiCompatibleChatRequest(
    Map<String, dynamic> payload, {
    bool isMistral = false,
  }) {
    final rawMessages = payload['messages'];
    if (rawMessages is! List) return payload;
    payload['messages'] = _sanitizeMessagesList(
      rawMessages,
      isMistral: isMistral,
    );
    return payload;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    http.BaseRequest requestToSend = request;

    if (request.method.toUpperCase() == 'POST' &&
        request.url.path.contains('chat/completions') &&
        request is http.Request) {
      try {
        final decoded = jsonDecode(request.body);
        if (decoded is Map<String, dynamic>) {
          bool changed = false;
          final messages = decoded['messages'];
          if (messages is List) {
            for (final m in messages) {
              if (m is Map) {
                if (m.containsKey('content') && m['content'] == null) {
                  m['content'] = '';
                  changed = true;
                }
              }
            }
          }
          final patchedPayload = _sanitizeOpenAiCompatibleChatRequest(
            decoded,
            isMistral: isMistral,
          );
          if (customReasoningEffort != null &&
              customReasoningEffort!.isNotEmpty &&
              !patchedPayload.containsKey('reasoning_effort')) {
            patchedPayload['reasoning_effort'] = customReasoningEffort;
          }
          if (disableThinking) {
            final existingKwargs = patchedPayload['chat_template_kwargs'];
            if (existingKwargs is Map) {
              final kwargsCopy = Map<String, dynamic>.from(existingKwargs);
              kwargsCopy.putIfAbsent('enable_thinking', () => false);
              patchedPayload['chat_template_kwargs'] = kwargsCopy;
            } else if (existingKwargs == null) {
              patchedPayload['chat_template_kwargs'] = <String, dynamic>{
                'enable_thinking': false,
              };
            }
          }
          changed = true;

          if (changed) {
            final cleanHeaders = Map<String, String>.from(request.headers);
            cleanHeaders.removeWhere(
              (key, _) =>
                  key.toLowerCase() == 'content-length' ||
                  key.toLowerCase() == 'x-request-id',
            );
            requestToSend = http.Request(request.method, request.url)
              ..headers.addAll(cleanHeaders)
              ..body = jsonEncode(patchedPayload);
          }
        }
      } catch (_) {}
    }

    // Strip X-Request-ID on all outgoing requests to prevent Flutter Web CORS
    // preflight failures on OpenAI-compatible gateways that do not list
    // x-request-id in Access-Control-Allow-Headers.
    requestToSend.headers.removeWhere(
      (key, _) => key.toLowerCase() == 'x-request-id',
    );

    if (resolveAuthorizationHeader != null) {
      final authHeader = await resolveAuthorizationHeader!();
      if (authHeader != null && authHeader.isNotEmpty) {
        requestToSend.headers.removeWhere(
          (key, _) => key.toLowerCase() == 'authorization',
        );
        requestToSend.headers['Authorization'] = authHeader;
      }
    }

    final streamed = await _inner.send(requestToSend).timeout(timeout);

    if (!request.url.path.contains('chat/completions')) {
      return streamed;
    }

    final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();
    final bool isStreaming =
        contentType.contains('text/event-stream') ||
        contentType.contains('event-stream') ||
        (requestToSend is http.Request &&
            requestToSend.body.contains('"stream":true'));

    if (isStreaming) {
      final lineBuffer = StringBuffer();
      final transformer = StreamTransformer<String, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          lineBuffer.write(chunk);
          final current = lineBuffer.toString();
          final lastNewline = current.lastIndexOf('\n');
          if (lastNewline < 0) return;

          final completePart = current.substring(0, lastNewline + 1);
          final remainder = current.substring(lastNewline + 1);
          lineBuffer
            ..clear()
            ..write(remainder);

          final lines = completePart.split('\n');
          final out = StringBuffer();
          for (int i = 0; i < lines.length - 1; i++) {
            out.write(_patchSseLine(lines[i]));
            out.write('\n');
          }
          if (out.isNotEmpty) {
            sink.add(utf8.encode(out.toString()));
          }
        },
        handleDone: (sink) {
          final remaining = lineBuffer.toString();
          if (remaining.isNotEmpty) {
            sink.add(utf8.encode(_patchSseLine(remaining)));
          }
          lineBuffer.clear();
          sink.close();
        },
      );

      return http.StreamedResponse(
        streamed.stream
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(transformer),
        streamed.statusCode,
        headers: streamed.headers,
        isRedirect: streamed.isRedirect,
        persistentConnection: streamed.persistentConnection,
        reasonPhrase: streamed.reasonPhrase,
      );
    }

    final bodyBytes = await streamed.stream.toBytes().timeout(timeout);
    final bodyStr = utf8.decode(bodyBytes);

    String patched = bodyStr;
    try {
      final dynamic decoded = jsonDecode(bodyStr);
      if (decoded is Map<String, dynamic>) {
        if (_sanitizeResponseMap(decoded)) {
          patched = jsonEncode(decoded);
        }
      }
    } catch (_) {}

    final patchedBytes = utf8.encode(patched);
    return http.StreamedResponse(
      http.ByteStream.fromBytes(patchedBytes),
      streamed.statusCode,
      contentLength: patchedBytes.length,
      headers: streamed.headers,
      isRedirect: streamed.isRedirect,
      persistentConnection: streamed.persistentConnection,
      reasonPhrase: streamed.reasonPhrase,
    );
  }

  static String _patchSseLine(String line) {
    final hasTrailingCr = line.endsWith('\r');
    final trimmed = line.trim();
    if (trimmed.startsWith(':')) {
      // Translate SSE comment keep-alive pings (`: keep-alive`) into a benign
      // empty OpenAI delta chunk so downstream stream inactivity timers reset
      // during long cold prefills (e.g. Hypura Disk KV snapshot creation).
      const rewritten =
          'data: {"id":"keepalive","object":"chat.completion.chunk","created":0,"model":"","choices":[{"index":0,"delta":{},"finish_reason":null}]}';
      return hasTrailingCr ? '$rewritten\r' : rewritten;
    }
    if (trimmed.startsWith('data:') && trimmed.length > 5) {
      final jsonStr = trimmed.substring(5).trim();
      if (jsonStr != '[DONE]' && jsonStr.isNotEmpty) {
        try {
          final decoded = jsonDecode(jsonStr);
          if (decoded is Map<String, dynamic> && _sanitizeResponseMap(decoded)) {
            final rewritten = 'data: ${jsonEncode(decoded)}';
            return hasTrailingCr ? '$rewritten\r' : rewritten;
          }
        } catch (_) {}
      }
    }
    return line;
  }

  @override
  void close() => _inner.close();
}

/// Backwards compatible subclass for Mistral-specific configuration.
class _MistralPatchClient extends _OpenAiCompatiblePatchClient {
  _MistralPatchClient(
    super.inner, {
    super.timeout = const Duration(seconds: 180),
    super.customReasoningEffort,
    super.resolveAuthorizationHeader,
  }) : super(isMistral: true);
}

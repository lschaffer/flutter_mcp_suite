import 'package:flutter/widgets.dart' show LocalizationsDelegate;
import 'package:material_ui/material_ui.dart' as material_ui;

export 'package:material_ui/material_ui.dart'
    hide GlobalMaterialLocalizations;

export 'playground_controller.dart';
export 'src/local_mcp_client.dart';
export 'src/mcp_localizations.dart';
export 'src/utils/mime_utils.dart';
export 'src/utils/image_optimizer.dart';
export 'src/utils/markdown_style_sheet.dart';
export 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
export 'src/utils/platform_file/platform_file.dart';
export 'src/utils/platform_directory/platform_directory.dart';
export 'src/services/embedded_llm/embedded_model.dart';
export 'src/services/embedded_llm/embedded_model_manager.dart';
export 'src/services/embedded_llm/embedded_llm_driver.dart';
export 'src/services/foundry/foundry_process.dart';
export 'src/skills/file_system_skill_storage_adapter.dart';
export 'src/skills/web_skill_storage_adapter.dart';
export 'src/skills/skill_zip_importer.dart';
export 'src/skills/skill_zip_exporter.dart';
export 'src/widgets/agent_inspector.dart';
export 'src/widgets/chat_bubble.dart';
export 'src/widgets/edit_mcp_dialog.dart';
export 'src/widgets/initial_mcp_install_progress_dialog.dart';
export 'src/widgets/llm_config_form.dart';
export 'src/widgets/claude_code_config_panel.dart';
export 'src/widgets/llm_profiles_tab.dart';
export 'src/widgets/mcp_server_registry_tab.dart';
export 'src/widgets/registered_tools_dialog.dart';
export 'src/widgets/remote_mcp_dialog.dart';
export 'src/widgets/server_tools_dialog.dart';
export 'src/widgets/settings_drawer.dart';
export 'src/models/queued_prompt.dart';
export 'src/models/skill_def.dart';
export 'src/models/system_prompt_template.dart';
export 'src/models/workflow_def.dart';
export 'src/widgets/active_skill_banner.dart';
export 'src/widgets/skill_details_dialog.dart';
export 'src/widgets/skill_wizard_dialog.dart';
export 'src/widgets/skills_manager_dialog.dart';
export 'src/widgets/workflow_save_dialog.dart';
export 'src/widgets/workflow_load_dialog.dart';
export 'src/widgets/sub_prompt_list_editor.dart';
export 'src/widgets/embedded_llm/add_gguf_dialog.dart';
export 'src/widgets/embedded_llm/embedded_model_picker_widget.dart';
export 'src/widgets/embedded_llm/hf_discover_dialog.dart';
export 'src/models/sub_agent_execution.dart';
export 'src/eval/eval_controller.dart';
export 'src/widgets/memory_archive_dialog.dart';
export 'src/widgets/dynamic_skill_dock.dart';
export 'src/widgets/eval_benchmark_dialog.dart';
export 'src/services/clipboard_content_service.dart';
export 'src/services/model_pricing_service.dart';
export 'src/services/document_export_service.dart';
export 'src/services/flutter_token_store.dart';
export 'src/services/tool_permission_service.dart';
export 'src/widgets/pending_tool_approval_card.dart';
export 'src/widgets/prompt_queue_panel.dart';
export 'src/widgets/mcp_chat_input_bar.dart';
export 'src/widgets/mcp_chat_view.dart';
export 'src/widgets/sso_login_dialog.dart';
export 'src/widgets/stepped_thinking_indicator.dart';
export 'src/utils/mcp_dialog_helpers.dart';

/// Localizations delegate for [material_ui] widgets supporting 79+ languages.
typedef MaterialUiLocalizations = material_ui.GlobalMaterialLocalizations;

/// The complete list of localizations delegates for [material_ui] widgets:
/// [GlobalCupertinoLocalizations.delegate], [GlobalMaterialLocalizations.delegate], [GlobalWidgetsLocalizations.delegate].
const List<LocalizationsDelegate<dynamic>> materialUiLocalizationsDelegates =
    material_ui.GlobalMaterialLocalizations.delegates;



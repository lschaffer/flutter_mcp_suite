# Flutter MCP Suite Monorepo

> [!NOTE]
> This project was created and is actively maintained mostly using agentic coding tools. The core monorepo and its packages were built with **Google Antigravity IDE** (powered by models from **Gemini 3.6 Flash** to **Gemini 4 Neon**), and specific components (such as some examples) were developed using [**TealKit Coder**](https://github.com/lschaffer/tealkit/tree/master/src/cli) / [**VS Code**](https://github.com/lschaffer/tealkit/tree/master/src/cli.vscode) with **DeepSeek-V4 Flash/Pro**. It stands as a real-world demonstration of building production-ready Dart packages and interactive Flutter libraries using agentic workflows.

Welcome to the **Flutter MCP Suite** monorepo! This project is modularized into dedicated packages spanning headless pure-Dart execution, shared UI widgets, classic AI agent chat interfaces, and dynamic generative UI rendering via **A2UI** (`flutter_a2ui_mcp`).

---

## 📦 Packages

| Package | Description | Directory |
|---|---|---|
| **[`dart_mcp_core`](dart_mcp_core)** | Pure Dart core engine. Handles agent orchestration, LLM service adapters, MCP client transport (HTTP/SSE/stdio subprocesses), and loop execution — **no Flutter dependencies**. | [`/dart_mcp_core`](dart_mcp_core) |
| **[`flutter_ui_mcp_core`](flutter_ui_mcp_core)** | Shared Flutter UI library containing reusable controllers, modular `McpChatInputBar`, LLM forms, MCP server manager tabs, settings dialog helpers, and the side-by-side **Agent Inspector** panel — **no native C++ dependencies**. | [`/flutter_ui_mcp_core`](flutter_ui_mcp_core) |
| **[`flutter_ui_mcp`](flutter_ui_mcp)** | Classic AI Agent widget (`McpPlayground`) & headless `McpChatView` for Flutter. Supports custom `topBarBuilder` and `settingsDialogBuilder` for integration in existing multi-window or grid-based desktop and mobile apps — **lean & lightweight**. | [`/flutter_ui_mcp`](flutter_ui_mcp) |
| **[`flutter_ui_mcp_embedded`](flutter_ui_mcp_embedded)** | Opt-in companion package providing on-device GGUF model execution via `llamadart` (`llama.cpp` and WebGPU). Keeps the base UI packages completely free of native C++ bloat. | [`/flutter_ui_mcp_embedded`](flutter_ui_mcp_embedded) |
| **[`flutter_a2ui_mcp`](flutter_a2ui_mcp)** | Standalone dynamic **A2UI** (`a2ui_flutter`) widget. Enables LLMs to emit structured UI components and render rich, interactive Flutter widgets directly in the conversation flow. | [`/flutter_a2ui_mcp`](flutter_a2ui_mcp) |

---

## 🚀 Examples

We provide several runnable example applications across Flutter, A2UI (`flutter_a2ui_mcp`), and headless Dart:

### 🎨 A2UI (Generative UI — `flutter_a2ui_mcp`) Examples
* **[Model Cost & Architecture Optimizer](examples/a2ui/example_a2ui_model_optimizer)**: Dynamic token pricing matrix, scaling expenditure curves, and tiered LLM routing using `ModelPricingService`.
* **[Autonomous Multi-Agent Mission Control](examples/a2ui/example_a2ui_agent_swarm)**: Orchestrating autonomous specialist subagents with live pipeline progression and interactive human-in-the-loop approval gates.
* **[File ETL & Data Transformation Studio](examples/a2ui/example_a2ui_file_etl)**: Resilient attachment processing, schema inspection, filtered data preview tables, and artifact exports.
* **[Model & Prompt Benchmark Lab](examples/a2ui/example_a2ui_benchmark_lab)**: Evaluating latency, accuracy, and cost trade-offs with scorecards, radar quality charts, and winner badges.
* **[Travel & Accommodation Planner](flutter_a2ui_mcp/example)**: Primary showcase — interactive travel and stay planner with SerpAPI live search, date range pickers, accommodation style chips (hotels, apartments, glamping), rich photo cards, day-by-day itineraries, and JPG export.
* **[Custom PC Rig Builder & Hardware Store](examples/a2ui/example_a2ui_pc_builder)**: Interactive hardware store configurator with socket platform selectors (AMD AM5 vs Intel LGA1700), dynamic product catalog grids with photos and specs, cart invoicing, and order checkout.
* **[Dynamic Weather Generator](examples/a2ui/example_a2ui_weather)**: Interactive weather generator demonstrating model-generated input forms, live `fl_chart` visualizations, JPG export, and native Open-Meteo tool integrations.
* **[Smart Home & Climate Studio](examples/a2ui/example_a2ui_smarthome)**: Interactive climate controls, device toggle switches, and energy consumption bar charts.
* **[Financial Portfolio & Budget Planner](examples/a2ui/example_a2ui_finance)**: Interactive expense pie charts (`fl_chart`), savings sliders, and compound interest projection curves.
* **[Data Visualizer & Query Studio](examples/a2ui/example_a2ui_data_studio)**: Executive dashboard generator with KPI metric cards, data tables, and dynamic trend charts.
* **[Filesystem Explorer](examples/a2ui/example_a2ui_filesystem)**: Interactive A2UI filesystem explorer showcasing folder tree navigation and file content inspection surfaces.

### 📱 Flutter (Classic UI) Examples
* **[Interactive Live Canvas](examples/flutter/example_interactive_canvas)**: Live dynamic canvas drawing copilot with tool-driven visual rendering and real-time generation.
* **[Primary Showcase App](flutter_ui_mcp/example)**: A comprehensive Flutter application demonstrating the `McpPlayground` UI widget with custom SSH, Open-Meteo weather, and fl_chart tool integrations.
* **[Device & Network Diagnostics Copilot](examples/flutter/example_device_diagnostics)**: Telemetry monitor with custom chat cards for battery, memory, CPU load, and network latency pings.
* **[Meeting Notes & Action Items Assistant](examples/flutter/example_audio_notes)**: Transcript processor with interactive action item checklist cards and markdown export.
* **[GitHub Issue Triage & PR Review Copilot](examples/flutter/example_github_triage)**: GitHub issue triage assistant with auto-labeling and inline PR code reviews.
* **[Embedded LLM Showcase](examples/flutter/example_embedded)**: A Flutter application pre-configured to run with a local on-device embedded LLM (`llamadart`) with zero external network dependencies.
* **[Progressive Tool Discovery Copilot](examples/flutter/example_progressive_tools)**: Demonstrates on-demand progressive tool discovery with `McpListToolsTool` & `McpCallToolTool` to handle vast catalogs of tools with ~93% prompt token savings.

### 💻 Dart (Headless) Examples
* **[Git Staged Diff Reviewer & PR Generator](examples/dart/git_review_skill)**: Automated git inspection workflow analyzing staged diffs with `dart analyze` and exporting `PR_REVIEW.md`.
* **[API Endpoint Health & Schema Prober](examples/dart/api_tester_skill)**: REST health-checking agent benchmarking endpoint latency and producing `API_DIAGNOSTICS.md`.
* **[SQLite Database Analyst & Executive Reporter](examples/dart/sqlite_analyst_skill)**: Database exploration agent introspecting schemas, executing SQL queries, and exporting `DATABASE_REPORT.md`.
* **[Skill Importer Example](examples/dart/skill_example)**: Demonstrates importing an agentskills.io-compatible [`skill.md`](examples/dart/skill_example/skill.md) with multi-turn prompts, executing a web search + HTML chart generation workflow via `McpAgentEngine`.
* **[Local Filesystem Inspector](examples/dart/local_filesystem_example)**: A headless agent configured to install and run the official `@modelcontextprotocol/server-filesystem` Node.js server via NPX to inspect and sort local files.
  
  ![Local Filesystem Inspector Screenshot](./screenshots/example_dart/local_filsystem_test.png)

* **[Interactive CLI Chat Agent](examples/dart/cli_example)**: An interactive command-line interface loaded dynamically via configurations, allowing you to have a multi-turn chat conversation with LLMs using local Node/Python subprocess MCP tools.

  ![Interactive CLI Chat Agent Screenshot](./screenshots/example_dart/cli_filesystem_test.png)

* **[Embedded Model Runner](examples/dart/embedded_example)**: A pure Dart console example that downloads a `Qwen2.5-3B` GGUF model directly from Hugging Face with real-time download progress, initializes `llamadart`, registers native weather tools, and runs an offline agent with real-time token-by-token streaming.

---

## 💡 Example Prompts & System Prompts for UI Showcases

Quick prompts to copy-paste and test the interactive tools and widgets in the new UI examples:

| Example Application | Category | Try Asking / Prompting |
| :--- | :--- | :--- |
| **[Model Cost Optimizer](examples/a2ui/example_a2ui_model_optimizer)** | A2UI | `"Compare current pricing, context limits, and token costs for o3-mini, Claude 3.7 Sonnet, DeepSeek Chat, Gemini 3.7 Flash, and local Llama 3.3."`<br>`"Simulate our monthly cost for 100,000 queries with 1,800 prompt tokens and show a cost curve chart."`<br>`"Recommend an optimal tiered multi-model routing architecture for a \$250 budget."` |
| **[Multi-Agent Mission Control](examples/a2ui/example_a2ui_agent_swarm)** | A2UI | `"Query the active swarm pipeline status and render the specialist agent progress timeline."`<br>`"Spawn our autonomous Security Auditor subagent to perform a full vulnerability scan on the authentication service."`<br>`"The QA Test Engineer wants to run a high-volume destructive stress test on the staging database. Trigger a human decision gate."` |
| **[File ETL & Data Studio](examples/a2ui/example_a2ui_file_etl)** | A2UI | `"Inspect our attached customer orders CSV file and display the dataset summary card and detected schema."`<br>`"Filter the customer orders for high-value paid enterprise deals (order_value >= 4000) and show an interactive data preview table."`<br>`"Export the transformed high-value dataset as a production-ready SQL table creation and insert schema."` |
| **[Benchmark Lab](examples/a2ui/example_a2ui_benchmark_lab)** | A2UI | `"Benchmark our JSON entity extraction prompt against Claude 3.7 Sonnet, o3-mini, DeepSeek Chat, and Gemini 3.7 Flash."`<br>`"Evaluate the Pareto trade-offs focusing on cost-efficiency and recommend the winning model."` |
| **[PC Rig Builder & Store](examples/a2ui/example_a2ui_pc_builder)** | A2UI | `"Help me pick components for an AMD AM5 gaming build with a $1900 target budget."`<br>`"Show all available graphics cards with pictures and specs."`<br>`"Assemble the build and show my order summary checkout cart."` |
| **[Smart Home Studio](examples/a2ui/example_a2ui_smarthome)** | A2UI | `"Check current home climate status and show an interactive thermostat for the Living Room."`<br>`"Show all lights and switches with interactive toggles so I can adjust them."`<br>`"Analyze daily energy consumption and render a room-by-room bar chart."` |
| **[Finance & Budget Planner](examples/a2ui/example_a2ui_finance)** | A2UI | `"Break down my monthly expenses and display an interactive category pie chart."`<br>`"Give me budget adjustment sliders to calculate projected annual savings."`<br>`"Simulate compound growth if I invest $500/month at 8% annual return over 10 years."` |
| **[Data Visualizer Studio](examples/a2ui/example_a2ui_data_studio)** | A2UI | `"Load our quarterly sales dataset and show executive KPI cards for MRR, Churn, and ARPU."`<br>`"Display top enterprise accounts in an interactive data table."`<br>`"Plot monthly revenue growth over the past 12 months as a smooth curve chart."` |
| **[Device Diagnostics Copilot](examples/flutter/example_device_diagnostics)** | Flutter MCP | `"Inspect my device telemetry, CPU cores, and memory allocation."`<br>`"Ping 1.1.1.1 and 8.8.8.8 to benchmark my network latency."`<br>`"Perform a complete system audit and export a diagnostic summary report."` |
| **[Audio & Meeting Notes](examples/flutter/example_audio_notes)** | Flutter MCP | `"Load the latest team sync transcript and summarize key discussion points."`<br>`"Extract all action items from the meeting with owners, priorities, and deadlines."`<br>`"Compile executive meeting minutes and export the notes to markdown."` |
| **[GitHub Issue Triage](examples/flutter/example_github_triage)** | Flutter MCP | `"Fetch and list open repository issues currently awaiting triage."`<br>`"Triage issue #42: classify severity, suggest labels, and assign a priority level."`<br>`"Draft a structured pull request code review with inline suggestions."` |
| **[Progressive Tool Discovery](examples/flutter/example_progressive_tools)** | Flutter MCP | `"Check cloud cluster telemetry for prod-us-east-1 and notify #devops-alerts on Slack."`<br>`"Inspect the cache store and calculate compute costs for 12 instances."`<br>`"Query the users database table for recent records and benchmark API latency."` |
| **[Sub-Agent Orchestrator](examples/flutter/example_subagents_orchestrator)** | Flutter MCP | `"Audit our payment infrastructure: delegate security audit to Security Analyst, and telemetry investigation to Performance Engineer."`<br>`"Investigate high p99 latency in database pool and delegate code inspection to Database sub-agent."` |
| **[Episodic Memory Archive](examples/flutter/example_episodic_memory)** | Flutter MCP | `"Why did we migrate away from stateless JWTs in Sprint 12? Query our memory archive."`<br>`"What connection pool size was chosen for PostgreSQL in Sprint 14 and why?"`<br>`"What was our Sprint 18 decision regarding offline AI diagnostics on mobile?"` |
| **[Dynamic Skills Dock](examples/flutter/example_dynamic_skills)** | Flutter MCP | `"Activate the sql_optimizer skill and optimize this query: SELECT * FROM orders WHERE customer_id = 42;"`<br>`"Activate the security_auditor skill and audit https://api.mcp-store.internal for CORS and CSP."`<br>`"Activate the release_manager skill and compile release notes for version 1.3.0."` |
| **[Multimodal Media Studio](examples/flutter/example_multimodal_vision)** | Flutter MCP | `"Analyze the staged screenshot and specification document: check for RenderFlex overflow issues and execute analyze_ui_wireframe."`<br>`"Inspect attached spec markdown and check for mobile accessibility defects."` |
| **[Agent Benchmark Studio](examples/flutter/example_agent_eval)** | Flutter MCP | `"Open Benchmark Studio to run automated test assertions across math reasoning, structured JSON formatting, tool echo verification, and safety guardrails with real-time pass-rate telemetry."` |

> 💡 **Tip after running (`flutter run -d windows` / `-d chrome`)**:
> Each example project folder includes a pre-configured `skill.md` (AgentSkills.io standard) defining its workflow, system prompt, and tools. After launching the app, you can simply click **Skills** &rarr; **Import Skill** and select `skill.md` to automatically load the tailored system prompt and enable the required tools — or manually verify that the custom tools are checked in the **Tools** drawer / panel and paste the example prompts below.


## 🎥 Demo Videos & Visuals

### 🏖️ A2UI Travel & Stay Planner
![A2UI MCP Travel Demo](./screenshots/video/genui_mcp_travel_example.gif)

### 💻 Flutter SSH & Terminal Tasks
![SSH MCP Demo](./screenshots/video/mcp_playground_ssh_chart_test.gif)

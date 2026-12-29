# Local agent usage

Token usage and Electricity usage have separate sidebar entries and independent dates. Day, week, month and year ranges use the system time zone. Token usage opens on the current month by default. When records are available, the first card in Live metrics summarizes today’s usage across all tools. Usage and allowance appear independently. If both are missing or scanning is paused, open Token usage from the sidebar to manage sources or resume scanning. Click the total to open the day view or click an allowance to jump to its section. When available, the card shows up to two current windows from a single quota pool. A pinned quota takes precedence. Without a pin, the card prefers the shared Codex pool, then another available shared pool.

The calendar shows the current week and the previous 17 weeks for the selected agent. Colors reflect daily totals relative to the highest day in that grid. Dates before the first record and future dates are inactive. Click a day to view its hourly breakdown. The latest allowance report stays independent of the history selection.

## Engine and coverage

Starting in 1.18.16, ShowMac directly bundles the MIT-licensed [Tokscale core](https://github.com/junhoyeo/tokscale), pinned at `82613d2f5e96654ce3729892afbb0025979f1c75`. The source sheet lists all 60 supported clients. The agent filter lists clients with recorded usage. No Node, Python, Rust installation, account login or API key is required on the user's Mac.

Sources include Codex, Claude Code, Cursor, Gemini, OpenCode, Cline, Roo Code, Kilo Code, Kiro, Zed, Trae, Warp, GitHub Copilot, OpenClaw, Kimi, Qwen and the other clients listed in [the complete source catalog](AGENT-USAGE.md). ShowMac uses upstream parsers and deduplication directly rather than maintaining a second hand-written implementation.

Support means the pinned upstream local format is recognized. It does not guarantee every installed tool writes readable usage, or that every release of that tool uses the same format. Cursor requires usage previously synced into Tokscale's local `cursor-cache`; Trae, Warp and other cached/export sources also depend on available local files. ShowMac does not log in, sync usage from providers, or read credentials. Missing data is shown as unavailable. Web chats and other devices are not automatically included.

Some upstream adapters (for example Kiro and Freebuff) estimate tokens from local text when exact counters are absent. The interface discloses upstream estimates; totals are not subscription quotas or invoices. This version exports token counts only, without model pricing.

## Counting and source controls

The bridge uses `parse_local_unified_messages_with_pricing_uncached(..., None)` with all 60 clients selected explicitly, including Cursor. Upstream handles fork/mirror/stream deduplication. It does not combine two parsers for the same source. Input includes upstream input, cache read and cache write; output includes upstream output and reasoning. Total includes input, output and any unclassified tokens. Cache and reasoning tokens count once. Unknown/partial data remains subject to upstream coverage.

Click the sliders button at the top right to open **Sources and counting method**. From there you can pause scans, search clients, display all supported sources, restore defaults, or add a custom data folder where supported by the upstream scanner. Custom folders supplement default discovery. Kilo CLI, Crush and Goose keep upstream automatic discovery because its extra-directory scanner excludes those clients. GUI apps may not inherit shell environment variables; use the folder picker where available.

## Storage and performance

While the window or popover is visible, or a usage metric is selected in the menu bar or desktop widget layouts, the app checks source metadata every minute on a utility queue. It reuses unchanged results and repeats full discovery every five minutes to find paths outside the primary catalog (such as editor profiles). A hidden app with only allowance metrics reads quota reports and skips usage parsing unless a local budget needs usage data. With neither metric selected, it suspends automatic scans until a view needs them again. On return it checks immediately if the last scan is at least a minute old. Local activity recorded by other tools remains in their logs. After five minutes without demand the app releases in-memory events backed by a saved cache. Manual refresh checks source changes.

The bundled native parser runs by absolute path, with a restricted environment and a 45-second timeout. It passes metadata through a pipe in batches of at most 1,024 events. The standalone JSON format remains available without `--stream`. No executable is downloaded or resolved from PATH. Tokscale's process-wide offline switch is enabled before parsing. No pricing, account-sync or telemetry API is called.

`~/Library/Application Support/ShowMac/agent-usage-cache.json` stores numeric counts, timestamps, model/source names and hashed event identifiers. ShowMac reads the original version 1 JSON cache. On the next successful refresh it writes version 2, grouping up to 1,024 events into each LZ4-compressed block. It reuses blocks whose events match the new results, then atomically replaces the cache file. The file remains user-private (0600) and contains no conversation text or login credentials. Parsing can read transcript files in memory to extract metadata or upstream estimates, but no transcript text leaves the parser. The old Swift-parser cache is left untouched. Existing electricity history is unchanged. A failed engine run preserves the last successful snapshot. Diagnostics retain read and parsing counts. Live metrics and Token usage omit log coverage warnings.

Source code and upstream license are vendored under `Vendor/tokscale`; app resources include `AgentEngineNotices.txt` with upstream MIT, nested Apache-2.0 decoder and dependency notices. Source changes are recorded in `Vendor/tokscale/UPSTREAM.json`. Build/test toolchain is Rust 1.97.1, pinned lockfiles; release targets are Intel/Apple Silicon, macOS 11+. Test fixtures do not read private sessions. UI previews use synthetic sample data.

## Menu bar and account allowance (1.18.17)

Use the pin button beside Token usage, or a quota card's pin, to add a menu bar component. Its editor selects a tool, Day/Week/Month/Year history range, quota window, display style, icon and independent color. Monochrome stays the default. Token sparklines use their actual reporting interval; percentages do not borrow a CPU warning scale. The popover starts with a compact Token summary when usage or allowance is available and the summary is enabled. It opens the period and agent of the first pinned usage component, defaulting to today across all tools.

Account allowance is provider-reported percentage, separate from local token totals and the historical date filter. It is not an absolute remaining-token balance. The standard Codex pool is preferred over independent model pools unless a specific window is chosen. Readings older than 15 minutes, more than a minute in the future, or past their reported reset time are not shown as current. A reset never creates a fabricated 100% value.

Codex reads bounded tails (up to 1 MiB each) from at most 32 recently modified local JSONL rollouts. Discovery is capped at 20,000 files. It uses token_count rate_limits metadata and the actual window_minutes, percentage and reset fields. It does not open auth.json, use the Keychain, contact account APIs or infer a signed-in account identity. The UI describes the tool's last local report; switching accounts without a new report cannot identify a new account.

Open **Token usage → Manage allowances → Claude Code → Claude Code sync**, even when no allowance has been reported. Claude Code sync is off until explicitly enabled from the sheet. The sheet explains its change to ~/.claude/settings.json. The command forwards existing status-line output and captures the documented rate_limits.five_hour / seven_day metadata. Its numeric cache is ~/Library/Application Support/ShowMac/ClaudeQuota/quota.json (0600). The original statusLine configuration, including its command, is separately saved as original-statusline.json (0600) for restoration. No other settings are copied into that restoration record. Conversation input is processed in memory and never written to the allowance cache. The inherited original command retains its previous behavior. Unknown settings formats and configurations changed by other tools are preserved instead of overwritten.

From 1.18.31, [all 60 agents accept quota reports](AGENT-QUOTAS.md). Each agent supports its own regularly updated JSON file, an optional matching CodexBar shared entry and a separate local token budget. Without a valid report the account percentage stays hidden. The local budget is labeled separately. No allowance is derived from a context window.

## Display units (1.18.18)

Chinese compact totals use 万 / 亿 / 万亿 (Traditional Chinese equivalents when selected), consistently in cards, menu bar components, the popover and tool totals. English keeps K/M/B. Precise sampled and model counts remain unabridged; only presentation changes, never accounting.

## Cache hit rate (1.18.20)

The summary card shows recorded cache-read tokens / input tokens for the selected tool and time range. Input already includes cache reads and cache writes; output is excluded. Aggregate counts first, then divide, rather than averaging per-event percentages. The summary hides the rate when no input is recorded or the counters are inconsistent. Hover to inspect the exact numerator and denominator. Counts remain stored unchanged; sources that omit cache details cannot describe their actual caching performance.

## Agent statistics

Use the Agent selector to filter agents with locally recorded usage, or click an agent row in Breakdown. Click the selected row again to show all agents. Cards, trends, models and agent rows share the selected date range and agent filter. Sort the list by total tokens, input, output, cache hit rate or name, then use the arrow button to reverse the direction. Missing cache hit rates remain last; all model records for one agent are combined before the rate is calculated. The list scrolls to expose every recorded agent, without a top-six cutoff. All 60 supported source adapters remain available in data sources.

## Model total display

The model chart groups identical model names across agents. With more than four groups, the chart shows the top three and combines the remainder. The sortable Models table keeps each agent and model pair separate. It shares the summary’s compact units, using English K/M/B from 1,000 and Chinese 万 / 亿 / 万亿 from 10,000 with Traditional Chinese equivalents where selected. Hover a model total to inspect its exact localized count; accessibility also retains the exact count. Raw records and exports are unchanged.

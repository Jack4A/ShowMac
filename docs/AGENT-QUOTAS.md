# Agent 额度与本机预算 / Agent allowances and local budgets

## 中文

在 **Token 统计** 右上角点击仪表盘图标 **管理额度**，搜索 [60 个 Agent](AGENT-USAGE.md) 中的任意一个。选择工具后，右侧显示它的有效额度、报告来源和可选预算。首页优先显示已固定的来源，最多同时展示两组。点击额度区域查看全部，在明细中可以分别固定不同工具、额度池和周期。

- Codex 根据本机用量日志中的账户报告自动更新。Claude Code 用户可选择 **Claude Code → Claude Code 同步**，在确认后启用可恢复的状态行集成。
- 如果已使用 CodexBar，可在 CodexBar 启用 `shareUsageWithCLI`，再在 ShowMac 勾选 **读取 CodexBar 共享额度**。仅使用共享缓存中与 Agent ID 匹配的额度窗口。
- 所有 Agent 都可接入 JSON 报告。可点击 **选择报告…** 关联一个有效文件，或将持续更新的文件放到 `~/Library/Application Support/ShowMac/Quotas/<agent-id>.json`。例如 Cursor 对应 `cursor.json`。下方示例中的数值是演示数据，接入时请由实际服务或可信导出工具填入。ShowMac 不会替你登录其他服务。
- 若工具没有提供额度，可在 **本机预算** 选择周期、填写 Token 上限并保存。按 Mac 当前时区的自然日、周、月或年计算，有本期用量记录才显示。此项会单独标为预算。它只反映本机日志，可能不含其他设备和未记录的请求。
- 报告由其他工具更新。窗口或弹层可见、菜单栏或小组件选用了相关指标时，ShowMac 大约每分钟重读一次，也可手动刷新。隐藏且没有显示需求时暂停定时读取，重新显示时按需刷新。只显示额度且没有本地预算时跳过完整用量解析。超过 15 分钟、已经重置或缺少有效用量的账户读数自动隐藏。固定在菜单栏的失效读数显示为 **—**。无法获取报告时不会用 Token 总量或上下文剩余空间代替账户余量。

## English

Open **Token usage → Manage allowances** (the gauge button) to search [all 60 agents](AGENT-USAGE.md). Live metrics prioritizes pinned allowances and shows up to two groups. Click the panel to open all groups. Each window can be pinned separately. The agent filter also works for sources with a current allowance and no usage history.

Codex uses recent local quota events. **Claude Code → Claude Code sync** offers a reversible status line integration. The **Read shared CodexBar allowances** option can read matching provider IDs from the [CodexBar shared CLI cache](https://github.com/steipete/CodexBar/blob/main/docs/cli.md) if you have already enabled `shareUsageWithCLI` in CodexBar. This uses its `CLIUsageCache/usage.json` under Application Support. ShowMac does not launch tools, request account API credentials or read a keychain for this feature.

For any agent, choose an existing report with **Choose report…** or arrange for a trusted exporter to update `~/Library/Application Support/ShowMac/Quotas/<agent-id>.json`. The exporter supplies actual service-reported percentages and timestamps. Services differ in their ability to expose such data. You can set an independent **Local budget** for logged tokens on this Mac. The budget uses local calendar boundaries and requires recorded usage in the selected period. It cannot account for other devices or unlogged requests.

## JSON

```json
{
  "provider": "cursor",
  "usage": {
    "updatedAt": "2026-12-15T07:00:00Z",
    "primary": { "remainingPercent": 65, "windowMinutes": 300, "resetsAt": "2026-12-15T09:00:00Z" },
    "secondary": { "remaining": 80, "limit": 200, "title": "Monthly requests" }
  }
}
```

These numbers and timestamps only illustrate the format. Use the exact [agent ID](AGENT-USAGE.md), service observation time and real window values. **Copy example** supplies a template for the selected ID.

- One report, an array of reports or an object containing an `entries` array is accepted. A selected report must include that agent and be current when attached. Explicit file selection overrides automatic readers until **Use default** is selected. Otherwise the order is a valid agent-specific file, native data, then the opt-in shared cache. Snapshots from different accounts are never added together.
- Include an ISO 8601 `updatedAt`. Each of `primary`, `secondary` and `tertiary` is optional. Use one measure per window, either `remainingPercent` (0–100), `usedPercent`, or `remaining` with a positive `limit`. Optional fields include ISO 8601 `resetsAt`, positive integer `windowMinutes` and a short `title`. Additional separate pools use `extraRateWindows` entries containing `id`, `title` and a `window` object. Synthetic placeholders and explicitly unknown windows are skipped.
- Save a regular JSON file up to 512 KiB and replace it atomically when the upstream report changes. No personal data, session tokens or credentials are required. ShowMac stores only the file association, local budget settings and sharing preference for these options. The app refreshes about once a minute. A report expires after 15 minutes or at its reset time, whichever comes first. File modification time cannot refresh a stale report.

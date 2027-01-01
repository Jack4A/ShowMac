# ShowMac

**English** | [简体中文](README.zh-CN.md)

<img src="Resources/AppIcon.png" width="76" alt="ShowMac">

**Check network speeds, temperature and fans in the Mac menu bar. Pick a day on the token calendar to compare usage by model.**

[Download for Apple Silicon](https://github.com/Jack4A/ShowMac/releases/download/v1.18.40/showmac-1.18.40-macOS-arm64.zip) · [Download for Intel](https://github.com/Jack4A/ShowMac/releases/download/v1.18.40/showmac-1.18.40-macOS-x86_64.zip) · [Website](https://show-mac.cc/en/) · [Release notes](docs/releases/v1.18.40.md)

**v1.18.40 (307)** · macOS 11+ · [MIT license](LICENSE) · [@Jack4A](https://github.com/Jack4A)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/overview-dark.png"><img src="docs/screenshots/v1.18.39/en/overview-light.png" width="1000" alt="Live CPU temperature, fan speed, network rates and daily usage with sample data"></picture>

### What’s new in v1.18.40

When ShowMac starts at login, it waits until you open the main window to create it. The menu bar keeps monitoring at your chosen interval. Hidden charts do less work, and power history saves only changed records between hourly updates.

Token scans pause when the window and popover are hidden and no menu bar or widget layout needs the data. Large usage reports now arrive in smaller batches to reduce memory and disk use.

### Features

| Feature | What you can do |
| --- | --- |
| Menu bar + popover | Combine icons, values and trends; choose 1–8 cards, drag to reorder or remove, and open details in one click. |
| Monitoring + diagnosis | Inspect readable sensors, recent trends, CPU limits and active processes. |
| Fan scenes | Choose CPU, GPU or the higher temperature as the curve input, save scenes, switch by app and optionally set a stop timer. |
| Token usage | Click a day on the 18-week heatmap to see hourly usage. Compare model shares and cache hits across 60 supported local sources. Available account allowances appear separately. |
| Network and electricity | Show upload and download in one icon. Electricity usage tracks measured power, energy and estimated costs independently. |
| Everyday settings | Launch at login, light/dark themes, language and updates. Settings also include closed-lid automation and Intel Turbo controls. |

## Download and launch

1. Open the [ShowMac website](https://show-mac.cc/en/#download) and choose your Mac’s chip. You can also download from [GitHub Releases](https://github.com/Jack4A/ShowMac/releases).
2. Download the ZIP for your Mac, extract it, and move **showmac.app** to **Applications**.
3. Launch the app and click its menu bar item for quick monitoring. Use Open main window for the full app.

| Mac | v1.18.40 archive | Control support |
| --- | --- | --- |
| Intel | `showmac-1.18.40-macOS-x86_64.zip` | Fan controls; Turbo Boost depends on an existing approved extension |
| Apple Silicon | `showmac-1.18.40-macOS-arm64.zip` | Experimental, capability-gated fan controls; Turbo Boost and power-optimization controls are unavailable; closed-lid mode is supported on eligible MacBooks |

The prebuilt app needs no Xcode, Swift or Python. Read-only monitoring does not require administrator authorization. Hardware control requests authorization when first needed. For the public release, use the notarized ZIP in GitHub Releases or on the website. CI build artifacts are for testing only. See the [Intel install guide](docs/INSTALL.txt) and [Apple Silicon guide](docs/INSTALL-arm64.txt).

Both packages target macOS 11. The same app build is checked on macOS 26 and 27; older systems have not all received physical-device validation. Sensor and fan capabilities depend on the Mac. See [Apple Silicon validation scope](docs/APPLE_SILICON_FANS.txt).

## Everyday use

**Live metrics** and the menu bar popover hide missing readings and keep measured zeros. Cards return in their saved order when readings resume. The dashboard shows recommendations when action is needed and status details when macOS limits performance or reports elevated thermal pressure. Open **Diagnostics & Logs → Performance diagnosis** for the full readings and coverage details.

| Task | Where to go |
| --- | --- |
| Quick readings and trends | Left-click the menu bar item. Click a card to open its details. Right-click the menu bar item for actions. |
| Full dashboard | Choose **Open main window** in the popover or click the Dock icon. |
| Check today’s tokens | At the top of **Live metrics**, see the combined total and hourly usage across tools. Click the total for today’s breakdown or an allowance bar for quota details. |
| Compare power and temperature | Below the token overview, see live power, today’s average and hourly energy use. The power chart shows the range measured over the last two minutes. Hover over either chart to see both readings and their sample times. Click a chart title for details. |
| Check battery life (preview) | On battery power, click **Time left** at the top of **Live metrics** to see average battery draw and the sampling period. When charge, voltage and current are available, ShowMac estimates runtime after one minute and updates it using up to the last 15 minutes of discharge. Plugging in, sleep or a sampling gap restarts the estimate. Use the pin in battery details to show it in the menu bar. |
| Inspect history | In **Live metrics**, click a metric or expand **Temperature trend** beneath the temperature and fan readings. Adjust the chart scale and line or area style. Auto range follows the available samples up to 10 minutes. Choose 5, 10 or 30 minutes for a fixed window. Hover or click the temperature chart to inspect a sample. **Pause chart** holds the plot and range statistics while the current reading keeps updating. CPU and memory details show the five processes using the most of each resource. |
| Find a sensor | Open **Hardware → Sensors → Overview** to compare temperatures at the same time. Click a reading for its trend or use the pin to add it to the menu bar. Switch to **All sensors** to filter by name, ID or type. |
| Investigate a slowdown | Open **Diagnostics & Logs** near the bottom of the sidebar. Choose **Performance diagnosis** for findings and evidence or **Process activity** for CPU, memory and disk activity. |
| Review or export | Open **Diagnostics & Logs → Activity log** to review recent actions and export samples. |
| Keep monitoring in the background | Close the main window. The Dock icon hides and menu bar monitoring continues. Use **Quit ShowMac** to exit fully. |

When ShowMac is active: **⌘P** opens the menu bar panel, **⌘0** opens the console, and **⌘Q** quits.

Short ranges show up to 30 minutes of detailed samples from this session. ShowMac saves hourly sensor summaries locally for up to 30 days. Gaps in sampling remain visible. Whole-machine CPU usage uses **100% for all cores**; process rankings use **100% per core** and may exceed 100%.

### Upload and download speeds

Open either speed at the bottom of **Live metrics** to see both rates on the left. Select **Download speed** or **Upload speed** to switch the chart on the right without losing the time range. The two cards below compare trends, minimums, sample means and maximums for both directions.

Choose **Pin to menu bar → Upload + Download** to stack ↑ upload above ↓ download in one menu bar item. This combines existing single-line speed readings in place and keeps separate graphs. Use the same menu to pin one direction or unpin a reading. You can also search for “network speed” in **Menu & Widgets → Menu bar** and click or drag the stacked preview.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/network-dark.png"><img src="docs/screenshots/v1.18.39/en/network-light.png" width="900" alt="Upload and download speeds and trends with sample readings"></picture>

To add a single direction to the popover, open the card editor with the pencil button and search for “network speed”.

ShowMac reads local byte counters on active Wi-Fi and Ethernet interfaces (`en*`) at the selected 2- or 5-second interval. The totals include LAN traffic and avoid counting VPN tunnels twice. Units are decimal, so 1 MB/s means 1,000,000 bytes per second. The first sample and gaps show **—**. An idle connection shows **0 B/s**.

### Fan presets and curves

Open **Hardware → Thermal control**, then choose **Auto**, **Quiet**, **Balanced**, **Boost** or **Custom**. Presets apply immediately. The table beside the curve shows the temperature and RPM for each point. Choose **Edit curve**, then select a point from the table or drag it on the chart. The current mode stays active until you apply the changes. Choose **Cancel** to discard the draft. Drag the final point vertically to set the curve's maximum speed within the fan's rated range. Lowering it caps earlier points too. Arrow keys fine-tune the selected point by 0.1°C or one percentage point of the rated speed range. Select **CPU**, **GPU**, or both checkboxes above the curve. With both selected, the higher temperature drives the same curve. Current temperatures and the effective input are shown alongside them. Thermal protection can override the curve's maximum speed.

Choose **Auto** to return control to macOS at any time. macOS then decides fan speed; the app's curve and temperature thresholds are inactive. App-controlled sessions keep running by default. Click **Set timer…** to return fans to system control after 15/30/60/120 minutes or a custom 1–1440 minutes. Cancel the timer to continue running. A timer applies to this app run only, keeps its original deadline across mode/app switches, and is not restored on relaunch. Quitting, a missing control sensor or a failed control check returns fans to macOS; thermal protection remains active throughout. The page shows continuous control or the remaining time, and flags high temperature with fans near minimum speed without silently taking control. **Fan test…** asks for confirmation before a five-second maximum-speed test.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/thermal-control-dark.png"><img src="docs/screenshots/v1.18.39/en/thermal-control-light.png" width="1000" alt="Thermal control with five equally sized fan presets and an editable temperature-to-RPM curve; Auto is selected"></picture>

### Saved fan scenes

Use **Thermal control → Choose scene** to switch between **Video editing**, **Gaming**, **Office**, **Media** and **Coding** templates. Each stores its own curve, CPU/GPU source and maximum-speed point. These scenes change fan control only; they do not change Turbo Boost or system power settings.

Choose **Create or manage scenes…** to open **Scenes & apps**. Use **New scene** to save the displayed curve under a new name; each scene has a menu for renaming or deleting it. Deleting the active scene returns fans to Auto. To update a selected scene, choose **Edit curve**, adjust its points, then click **Save and apply to scene**. Click the fan icon at the bottom of the menu bar popover to open **Thermal control** in the main window.

**Restore on launch** is enabled by default. After relaunch or wake, ShowMac restores the last successfully confirmed mode; selecting Auto remembers Auto. macOS may ask for authorization again. If a fan controller already owns the fans or required readings are unavailable, ShowMac reports the problem instead of claiming that the scene resumed. Disable the checkbox to stop automatic restoration.

### Switch scenes with your apps

<img src="docs/screenshots/v1.18.39/en/scene-manager.png" width="520" alt="Scenes and apps UI preview with named scenes, app associations and an opt-in automation switch">

Open **Scenes & apps** from Thermal control. Click the app icon beside a scene to link running apps, or choose another installed app. Each app maps to one scene. Turn on **Switch by app** when ready; it starts off.

A matching foreground app takes priority. Switching to an unrelated app keeps the matched workload scene while that app is running. When all linked apps quit, ShowMac returns to the mode selected before enabling automation. Rules and the enabled state survive relaunch; matching still depends on which apps are running. Choosing a mode or editing a curve manually pauses automation. Re-enable the switch to resume. A timed session ending or rejected control also pauses switching; it does not repeatedly request authorization. Only application identities are read—no window contents or Accessibility permission.

Before applying control, quit other fan controllers to avoid competing commands. On Intel, Turbo Boost control reuses an already installed, macOS-approved `com.rugarciap.DisableTurboBoost` extension. ShowMac does not bundle or download that driver.

### Launch at login

Enable **Settings → Monitoring & power → Launch at login** to run ShowMac in the menu bar after signing in, without opening its main window. If macOS requests approval, use the System Settings button beside the switch. Combine this with an explicitly enabled closed-lid automatic rule to recheck external power after login.

### Maintenance and This Mac

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/care-selection-dark.png"><img src="docs/screenshots/v1.18.39/en/care-selection-light.png" width="1000" alt="Review selected cache and log files before moving them to Trash"></picture>

**Maintenance** checks caches, system protections, startup items, applications, and files in Desktop and Downloads. Review individual files or combine results in Assistant. Confirm each app separately using **Uninstall…**. Moving files to Trash and changing launch settings also require explicit confirmation. Document versions, preference files, Mail downloads and Trash are read-only. App signature checks and system protection settings do not provide malware detection. Scanning selected locations requires a separately configured [ClamAV installation](https://docs.clamav.net/manual/Installing.html).

**This Mac** shows per-core CPU load, GPU history, disk I/O, network tools, battery and peripheral readings, recent trends and a local dashboard. Battery samples are kept locally for 24 hours. On-demand network tools can query Cloudflare for the public IP, ping the chosen destination, sample per-process traffic or change DNS with confirmation. Individual app version checks ask before sending a bundle identifier to Apple.

### Storage and resource controls

- **Storage** shows local disk capacity. Select a folder to scan it locally, then click a tile to explore its contents. Totals use allocated blocks of readable local files, skipping symlinks and other volumes. Shared APFS blocks can make the total differ from recoverable space.
- **Large files** and **Older files** show up to 200 entries each. Older files have been unchanged for over 180 days. **Duplicates** reads eligible files among the largest 200 on request, comparing separate SHA-256 digests of the data and resource forks. It skips files it cannot fully compare and keeps one copy per group. **Dev & AI** identifies tool directories for inspection in Finder.
- In **Folder**, search by name or sort by size or name. Click a row’s trash icon to remove one file or folder. For multiple items, select them and click **Move to Trash…** at the bottom or press `⌘ Delete`. Review the paths and sizes before confirming. Moving a folder includes all its contents. When you return to a folder, the toolbar shows the scan time if the app reused a recent result. Rescan to refresh it.
- Only eligible items inside your home folder can be moved. Open standard folders such as Desktop and Downloads to select their contents. ShowMac rechecks items and skips anything that changed or contains protected data. Items still take up space in Trash and can be put back in Finder until you empty it.
- Open **CPU** or **Memory** from the dashboard to review processes grouped by app and confirm a graceful quit. Recognized build and agent processes protect their parent apps. Clearing the disk cache requires separate confirmation and may require authorization. Files and memory in use by apps are unaffected.

### Mac mini mode

On a MacBook, open **Mac Management → Mac mini mode**. You can also click the laptop in the menu bar panel. Connect external power and approve the macOS authorization prompt. The Mac can then keep working with the lid closed. The display can still sleep. Keep vents clear and switch the mode off before packing your Mac.

- **No limit** is the default. The automatic rule waits for external power and survives relaunch. Choose **This session only** under **Run mode** for a manual session.
- Choose 30 minutes, 1, 2, 4 or 8 hours. The countdown starts after macOS confirms activation. Change the duration to restart the countdown, or choose No limit to cancel the timer.
- A timed session ends on expiry, unplugging, critical thermal pressure or quitting ShowMac. It does not resume on reconnect or relaunch.

ShowMac prepares a boot recovery job before changing the system `disablesleep` setting. An independent watchdog restores sleep when the app or control helper exits; if both are forcibly terminated, the next boot also restores it. Temporary recovery files are removed after restoration. Fan scenes, Turbo Boost and display sleep timers are unchanged. Desktop Macs cannot enable this mode. It uses system commands; physical closed-lid behavior still needs validation on each supported Mac/macOS combination.

### Build your menu bar

The first time you open **Menu & Widgets**, drag the network speed into the dashed box or click it to practice. You can skip this exercise and reopen it from **Menu & Widgets → Try dragging**. Practice leaves your settings unchanged.

In the editor, hover over a drop target to preview the new layout. Release to save. Press **Esc** or release outside the target to cancel.

1. Open **Menu & Widgets → Menu bar**. Drag a reading into the live preview or click it to add it. You can also search for a hardware sensor using the picker below the readings.
2. Drag an item within the preview to reorder it. Drag it to the trash to remove it. The same reading can appear more than once.
3. Click a component to edit its display style, icon and color. Choose a built-in symbol or your own image. Colors default to **Black & white (default)**; each component can use a preset or custom color.
4. Expand **Font and spacing** to adjust menu bar font, item spacing, whole-group outer padding, component inner padding and chart width. Both padding controls support **0**. Warning colors and chart fill can be toggled here.

### Choose the popover cards

Open **Menu & Widgets → Popover cards**. Drag a reading to insert it, drag a card to move it or click its minus button to remove it. Choose **Add card** for individual sensors. Keep 1–8 cards and toggle the Token summary and CPU rankings separately. The pencil in the popover opens the compact editor.

Hold and drag a popover card: drop onto another card to reorder, or into the removal zone at the bottom to remove. Clicking still opens details. Cancelling or dropping outside preserves the layout; at least one metric card stays. The Token summary appears first when usage or current allowance is available, even without a pinned item. It can be removed independently and restored with **Show Token usage and allowance** in Popover cards.

<img src="docs/screenshots/v1.18.39/en/status-drag-light.png" width="390" alt="Synthetic drag-state preview showing a lifted card and the bottom removal zone">

Menu bar components and popover cards are configured separately. The preview below shows sample readings from v1.18.39. In the new layout, fan modes, timers and scenes are in the main window.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/status-panel-dark.png"><img src="docs/screenshots/v1.18.39/en/status-panel-light.png" width="390" alt="Menu bar preview with Token usage, remaining quota, system readings and a power trend"></picture>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/settings-dark.png"><img src="docs/screenshots/v1.18.39/en/settings-light.png" width="1000" alt="Appearance, monitoring and updates in Settings"></picture>

### Electricity and token usage

Open **Token usage** or **Electricity usage** from **Usage statistics** in the sidebar, **Live metrics** or the menu bar’s More menu. Each page keeps its own date and period selection.

In **Electricity usage**, choose a source at the top right to see energy, estimated cost, average power and time logged by day, week, month or year. Click a date on the 18-week calendar for hourly totals. Click an hourly bar or table row to inspect measured power during that hour. Click it again to restore the automatic range. You can also select **Full day**. Hover or click the power curve to see a sample’s time and wattage.

Use **Set electricity rate** to enter your price per kWh and currency. No price is assumed. Estimates use the current flat rate, including when viewing history.

Device power, DC input power and battery discharge are recorded separately where available. Choose a source to inspect it; they are never added together. These are internal readings, not a wall-outlet meter or a utility bill. Coverage is shown explicitly. Recording continues while ShowMac runs, including when its window is hidden. Sleep, app exit and unreadable intervals are excluded. Local history is saved periodically and on normal sleep/quit, and survives relaunch. Power detail retains the original first, minimum, maximum and last sample per minute for seven days, then per hour; each point keeps its measured timestamp and wattage. Sampling gaps stay disconnected. Old energy-only history cannot reconstruct past power readings.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/electricity-dark.png"><img src="docs/screenshots/v1.18.39/en/electricity-light.png" width="1000" alt="Electricity details UI preview: recorded energy, estimated cost and measured power curve, using sample data and an example rate"></picture>

The **Token usage** chart supports the full **60-source Tokscale catalog**, including Codex, Claude Code, Cursor, Gemini, OpenCode, Cline, Roo Code, Kiro, Zed and GitHub Copilot. The sidebar opens today by default. The previous day, week, month or year is compared through the same local time. Completed periods use the full prior period. Missing records have no comparison and a zero baseline has no percentage. The **Today’s tokens** shortcut in Live metrics opens the hourly chart. Use the sliders button at the top right to search sources, change log folders or pause collection. Cache and reasoning categories are included in input/output once. Some upstream sources estimate tokens when exact counters are absent. These totals are not account quota or actual bills.

The stacked bars show input, output and unclassified tokens. Hover over a bar for exact counts, click to pin them and click again to release. The **Activity** calendar shows the last 18 weeks including this week. Hover for daily totals and click a day to see hourly usage. **Model mix** combines identically named models across the selected agents.

Switch between agents and models in **Breakdown**. Click a column heading to sort, then click again to reverse the order. Click an agent row to filter the charts. Click it again to show all agents. The info button shows exact cache and reasoning counts. The allowance panel shows current reports even when viewing history.

**Models** uses the same units as the summary, with K/M/B in English and 万 / 亿 / 万亿 in Chinese. English abbreviations start at 1,000, Chinese at 10,000. Hover a model total for its exact token count.

The **Cache hit rate** is recorded cache-read tokens ÷ input tokens. Input already includes cache reads and writes; output is excluded. Counts are summed before dividing, so larger requests carry the proper weight. When the whole period has no input, the rate is hidden. Individual rows without input show **—**. Hover for the exact numerator/denominator. Unreported cache details cannot describe a tool’s actual caching performance.

The native engine reads local logs, databases and exports offline. While usage is on display, ShowMac checks for changes every minute and reuses cached metadata. With only allowance metrics selected and no local budget, the hidden app skips full usage scans. Cursor requires a previously synced local Tokscale cache; ShowMac does not log in or sync accounts. Missing logs, web chats and other devices are outside coverage. Source settings allow pausing scans and adding folders where supported. No transcript text or credentials are cached or uploaded. [All sources and implementation](docs/TOKEN_USAGE.md).

Use the **pin** beside Token usage or an allowance card to show it in the menu bar. Open **Menu & Widgets**, then click that component to choose the tool, Day/Week/Month/Year period, allowance window, style, icon and color. Components default to monochrome. The dashboard and popover summarize today’s usage across all tools. Click the total for usage details or the remaining quota for each tool’s allowance windows. If no current reading is available, the quota shortcut opens allowance settings.

**Account allowances.** Open **Token usage → Manage allowances** using the gauge button. Codex reads local reports automatically. Claude Code offers optional status line sync. All 60 agents accept regularly updated JSON reports, and matching CodexBar shared reports can be enabled. Account percentages require a valid report. You can also set a separately labeled local budget based on recorded tokens. [Setup and file format](docs/AGENT-QUOTAS.md).

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/token-usage-dark.png"><img src="docs/screenshots/v1.18.39/en/token-usage-light.png" width="960" alt="Token usage with example trends, activity calendar, model shares and usage details"></picture>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/allowance-settings-dark.png"><img src="docs/screenshots/v1.18.39/en/allowance-settings-light.png" width="696" alt="Managing a quota report and local budget for one agent"></picture>

### Compact settings

**Live metrics** and **Menu & Widgets** open directly. Choose **Usage statistics** for tokens and electricity, **Hardware** for This Mac, sensors and thermal control, **Mac Management** for maintenance, storage and Mac mini mode, or **Diagnostics & Logs** for performance, processes and activity logs. Switch pages using the tabs at the top. Each group remembers its last page until you quit.

Click the sidebar button next to ShowMac or press **⌃⌘S** to switch between labels and icons only. Hover over an icon to see its name. ShowMac remembers your choice.

In **Menu & Widgets**, choose **Menu bar**, **Popover cards** or **Desktop Widgets** to edit that preview. Expand **Font and spacing** under the menu bar to change typography and padding. The popover gear opens its card editor. The laptop button toggles Mac mini mode on supported MacBooks.

On **Intel Macs**, **Settings → Monitoring & power → Turbo Boost** controls whether boosting is allowed. Off means the disable extension is confirmed loaded; unknown states cannot be toggled. It requires the existing macOS-approved extension described above. It does not indicate instantaneous CPU frequency. The Intel menu bar actions remain available; Apple Silicon does not show this setting.

### Appearance, language and widgets

Under **Settings → Appearance & language**, click the preview for **Follow system**, **Light** or **Dark**. **Interface language** offers English, Simplified/Traditional Chinese, Japanese, Korean, German, French and Spanish. The app defaults to following the system language; some other locales use explicit English fallbacks.

ShowMac pink highlights selections and primary actions. Across the dashboard, menu bar popover and widgets, jade marks CPU load and available quota, gold marks power, and violet marks token input. Temperature, fan speed, memory and token output use graphite. Warnings appear in orange or red. Cards and menus have solid neutral backgrounds. On macOS 26 and later, the sidebar and toolbar icon groups use Liquid Glass unless Reduce Transparency or Increase Contrast is enabled.

Selection menus and segmented controls use neutral highlights in both appearances, including fan presets, chart options, font, icon and color choices, and the popover time range. Use arrow keys and Return in an open selection menu; Escape cancels without closing the main popover. Custom colors and image selection still use the system panels.

Under **Monitoring & power**, choose a 2- or 5-second sampling interval or click **Refresh readings**. Under **About & updates**, click the ShowMac version to see the developer, license and GitHub links.

Open **Menu & Widgets → Desktop Widgets** (Notification Center before macOS 14) and select a size. Drop a reading onto another to replace it. Drag within the preview to reorder, or select a reading and use the arrows or minus button. With space available, choose **Add Metric** or drop onto the empty background. Small and medium widgets fit 1–3 readings and large widgets fit 1–5. Choose from CPU, GPU and storage temperatures, CPU usage, memory, battery level, time left (preview), fan speed, download and upload speeds, whole-device power, today’s tokens and remaining quota. Token readings are opt-in. The quota widget favors a pinned account window, then the lowest remaining percentage in the first available account group. Toggle trends and cooling status separately. A small widget highlights its first metric and opens its details when clicked.

**[Preview · Time left](docs/releases/unreleased.md)** is available in this branch. In **Menu & Widgets**, add **Time left** to the menu bar or a widget of any size. An estimate of 3 hours and 12 minutes appears as `3h12m`. The widget shows a dash on external power or when its sample is over five minutes old. Click the reading in a medium or large widget to open battery details. In a small widget, put **Time left** first to open battery details when you click the widget.

Edits apply immediately to widgets of the same size. Undo reverses the latest change. Reset affects only this size. Click **How to add** for setup instructions. Widgets support Notification Center on macOS 11+ and the desktop on macOS 14+. macOS schedules updates, so check the sample time on the widget.

## Check for updates

Open **Settings → About & updates → Check for updates**, or **ShowMac → Check for Updates…**. Background checks run at most once a day and can be disabled in Settings. When a stable update is available, choose the official website or GitHub, download the archive for your Mac, quit ShowMac and replace the app in Applications. Update checks request only public release metadata; hardware readings stay on your Mac.

## More screenshots

Rendered from **v1.18.39 / build 306**, using the English interface and isolated sample readings. These screenshots contain no personal usage, account or process data. [Capture records](docs/screenshots/v1.18.39/README.md).

<details>
<summary>Readable sensors and recent trends</summary>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v1.18.39/en/sensors-dark.png"><img src="docs/screenshots/v1.18.39/en/sensors-light.png" width="1000" alt="Sensors overview with readable labels, recent history, a search field and a link to all sensor readings"></picture>

</details>

<details>
<summary>CPU history and chart controls</summary>

<img src="docs/screenshots/v1.18.39/en/cpu-history.png" width="1000" alt="CPU detail with time range, pause, scale, line/area controls and sampled statistics">

</details>

## Build and check

Source builds require Git, Python 3, [rustup](https://rustup.rs/) with **Rust 1.97.1**, and full Xcode with the **macOS 26.5 SDK**. Use Xcode 26.5/26.6 or explicitly select a separately installed 26.5 SDK with Xcode 27 to keep the macOS 11 deployment target. There are no third-party Swift package dependencies; the native agent engine vendors Tokscale and uses pinned Cargo lockfiles. The first build compiles its Rust dependencies. Adjust `DEVELOPER_DIR` below to your Xcode installation.

```sh
export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
git clone https://github.com/Jack4A/ShowMac.git
cd ShowMac
rustup toolchain install 1.97.1 --profile minimal
make build
open build/showmac.app
```

`make build` packages the app, privileged helper, native agent engine with license notices, and WidgetKit extension and verifies signatures. To choose a destination, use `make build APP="$PWD/build/showmac.app"`.

```sh
make check
bash scripts/check-usage-engine.sh
make perf-smoke
```

Checks cover core policies, release verification, performance tools, localization, menu/card rendering and compatibility layouts. The synthetic stress suite uses isolated processes and does not write fan, Turbo or power settings. See the [performance guide](docs/performance/SUITE.txt) for standard/soak profiles, budgets and validation limits.

Maintainers run `make release` on a local Mac to build both architectures, sign with Developer ID, notarize with Apple and publish to GitHub. GitHub Actions runs supplemental checks on pull requests or manual dispatch. See [local releases](docs/CI-RELEASE.md).

## Project documentation

- [中文使用说明](README.zh-CN.md)
- [Development and Git conventions](docs/DEVELOPMENT.txt)
- [Hardware validation scope](docs/APPLE_SILICON_FANS.txt)
- [Product requirements](docs/PRODUCT_REQUIREMENTS.txt)
- [Performance scenarios](docs/performance/SCENARIOS.txt) · [Validation history](docs/validation/HISTORY.txt)
- [Release notes](docs/releases/) · [Historical plans](docs/plans/)
- [Archived 1.16 guide](docs/archive/README-1.16.md)

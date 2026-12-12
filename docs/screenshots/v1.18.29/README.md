# ShowMac 1.18.29 (296)

English and Simplified Chinese screenshots were rendered in light and dark appearances with the native app’s isolated fixtures. The Token dashboard, network speeds, account limits, sensors, power readings and application names are sample data. No personal usage logs or account data are included.

The arm64 capture build targets macOS 11 and uses the macOS 26.5 SDK. Captures ran on macOS 27 with `--appearance-ui-check --ui-check` and `THERMALSCOPE_CAPTURE_LANGUAGE` set to `en` or `zh`. The fixture names and PNG hashes are in [capture.json](capture.json). The rendering source is [CompatibilityUICheck.swift](../../../Sources/ThermalScope/Diagnostics/CompatibilityUICheck.swift).

These views use simulated readings and do not exercise hardware controls. The Intel Turbo control is rendered with an explicit fixture.

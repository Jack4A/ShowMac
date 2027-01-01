# 新版预告 · 预计续航

本功能目前在 `codex/battery-runtime` 分支中开发。官网仍提供 [v1.18.40 正式版](https://github.com/Jack4A/ShowMac/releases/tag/v1.18.40)。

- 在**状态栏与小组件**里，把**预计续航**拖到状态栏或小、中、大任一尺寸的小组件。也可以在电池详情里点图钉。示例读数 `3h12m` 表示约 3 小时 12 分钟。
- 使用电池时，ShowMac 用当前剩余电量和电压计算可用电能，再除以最近最多 15 分钟的平均放电功率。连续采样 1 分钟后显示初估。在**实时监测**中点**预计续航**可查看采样时长和平均功率。
- 需要设备提供电量、电压和电流。插电、睡眠或采样中断后重新估算。macOS 决定小组件的刷新时间，样本超过 5 分钟后小组件隐藏旧估算。

# Coming soon · Time left

This feature is in development on `codex/battery-runtime`. The website still serves [v1.18.40](https://github.com/Jack4A/ShowMac/releases/tag/v1.18.40).

- In **Menu & Widgets**, drag **Time left** into your menu bar or a small, medium or large widget. You can also use the pin in battery details. A reading of `3h12m` means about 3 hours and 12 minutes.
- On battery power, ShowMac divides the remaining energy by the average draw over up to 15 minutes. The first estimate appears after one minute of continuous sampling. Select **Time left** in **Live metrics** to see the sampling period and average draw.
- The device must report charge, voltage and current. Plugging in, sleep or a sampling gap restarts the estimate. macOS schedules widget refreshes. Widgets hide estimates over five minutes old.

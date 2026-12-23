# ShowMac 发布

- 用户要求发布官网下载版时，按 [本机发布流程](docs/CI-RELEASE.md) 在这台 Mac 上执行 `make release`。先提交版本变更并推送发布提交。不要启动、等待或下载 GitHub Actions 任务来发布。
- 使用本机 Xcode 做 Developer ID 签名和 Apple 公证。若命令行找不到账号，使用本机 Xcode Organizer 继续尚未提交的架构，获批后重跑同一命令。保留双架构、签名、公证票据、Gatekeeper 和下载摘要验证。
- 正式发布后核对 GitHub 标签与附件，按 [官网说明](website/README.md) 同步并验证中英文官网和两份下载。仅调整发布流程或测试脚本时不要发布新版本。

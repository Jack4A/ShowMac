# 在本机 Mac 发布 ShowMac

官网下载版使用维护者的 Mac 构建、签名和公证。GitHub 托管源码、版本标签和公开附件。发布脚本不启动或查询 Actions，也不下载 Actions 构建包。

## 准备版本

1. 更新 `Resources/Info.plist` 的三段版本号与构建号、两份 README、`docs/INSTALL*.txt` 和中英文发布说明 `docs/releases/vX.Y.Z.md`。界面变化时同步更新对应的截图和采集记录。
2. 在本机提交源码，保持工作区干净。使用完整 Xcode、macOS 26.5 SDK、Python 3、Rust 1.97.1、Node.js 22 和 GitHub CLI。Apple Silicon Mac 需要 Rosetta 来运行 Intel 版验证。
3. 在 Xcode 中登录 ShowMac 的 Apple Developer 团队 `35PQA6NV57`，使用 Developer ID Application 或团队的云签名权限。不要把证书、私钥、令牌或账号密码写入仓库。此流程只分发官网下载版，不向 App Store 提交。

本机脚本优先使用 `THERMALSCOPE_SDK` 指定的 SDK。如果未指定，依次检查当前 Xcode 和 `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`。这台 Mac 可使用 Xcode 27 和单独安装的 26.5 SDK。脚本不切换系统级 Xcode。构建仍检查二进制文件的实际 SDK、macOS 11 部署目标、弱链接和 Swift 运行库。

## 常规发布

将本次提交推到仓库的发布分支或当前开发分支，确认它是该分支的最新提交。无需事先打标签。执行以下命令会向 Apple 提交公证，在验证通过后公开发布 GitHub Release。

```sh
make release
```

本机先执行原生用例、Rust 引擎和网站测试，分别构建 Apple Silicon 与 Intel 包，校验两套原始附件并准备 Xcode 归档。每个版本和提交的文件保存在 `build/local-releases/v<版本>-<完整提交 SHA>/`。中断后在同一提交重新执行即可继续，已成功提交的架构会跳过上传。

### Xcode 签名和公证

- 命令行通过 `xcodebuild` 的 Developer ID 分发流程上传。若 Apple 仍在处理，等批准后重新执行原命令即可导出。
- 遇到 `exportArchive No Accounts` 时，脚本会打开本机 Xcode Organizer。针对尚未提交的 Apple Silicon 和 Intel 归档分别选择 **Distribute App → Direct Distribution**，核对团队、Developer ID、架构和构建号后提交。若需自定义分发方式，选择 **Custom → Developer ID → Upload**。
- 显示 **Ready to distribute** 后再次执行原命令。脚本按归档创建时间、应用信息和产品文件摘要匹配 Organizer 导入的副本，核对开发团队及 Apple 上传与处理结果。若有架构尚未获批，保留当前工作目录，避免重复提交。

### 公开发布与官网

1. 从 Xcode 导出带公证票据的两个 ZIP。核对原始包、归档输入和签名清单中的来源、SDK、版本、构建号和提交，并比对签名前后的二进制构建 UUID 和应用资源。解压后检查主程序、小组件、辅助程序及动态库的团队、签名、可信时间戳和增强运行时，并验证公证票据与 Gatekeeper。
2. 在这台 Mac 上分别运行两个正式包的隔离界面测试，比较 18 组浅色与深色窗口的布局和颜色。Intel 版通过 Rosetta 运行。该检查不代表已在不同 macOS 版本或 Intel 真机上运行。
3. `make release` 创建或复用同一提交的 GitHub 草稿，上传 `signing/signed/` 中的八个附件。首次上传后重新下载，逐个核对大小和 SHA-256，再校验签名与公证。只有草稿及本地包仍一致、工作区未变且版本标签尚不存在时才会公开并标为最新版。已有草稿缺少附件或内容不符时停止，不覆盖旧版本。
4. 发布后核对公开标签和八个附件。若发布提交来自开发分支，确认可以快进后将 `main` 同步到该提交。按[官网说明](../website/README.md)从公开 Release 重新下载并构建、部署，复查中英文页面、版本接口、两个下载跳转和 ZIP 摘要。脚本本身不推送分支或部署官网。

## 分步运行

| 命令 | 完成后停在 |
| --- | --- |
| `make release-prepare` | 本地测试、双架构打包与 Xcode 归档，不提交给 Apple |
| `make release-sign` | 本机签名、公证和导出，不访问 GitHub Release |
| `make release-verify` | 复验本地签名包、来源与双架构界面，不上传 |
| `python3 scripts/publish_signed.py` | 核验已有远程草稿，不创建或发布 |
| `make release` | 依次执行准备、签名、验证和 GitHub 正式发布 |

## 可选的跨系统检查

[Desktop checks](https://github.com/Jack4A/ShowMac/actions/workflows/build-release.yml) 仅在 PR 或手动触发时运行，保留 macOS 26 / 27 同一二进制文件的外观对比和临时签名测试包。工作流只读，推送 `main` 或版本标签不会启动它。远端排队、超时和测试附件均不参与本机发布。macOS 11/12 真机、硬件写入、睡眠唤醒和长时间验证仍需单独进行。

## Local release summary

Run `make release` from a clean, pushed release commit on the maintainer’s Mac. It builds both architectures, submits them to Apple with Developer ID, verifies the notarized downloads locally and publishes a checked GitHub draft. If Xcode opens Organizer, distribute each pending archive via Developer ID and rerun the command after Apple approval. Use `make release-prepare` for a build without submission. Follow the [website instructions](../website/README.md) after publication. GitHub Actions is optional and has no release permissions.

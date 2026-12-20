# CI 与发布 / CI and releases

工作流：[Build and Release](https://github.com/Jack4A/ShowMac/actions/workflows/build-release.yml)。

## 自动构建

推送 `main`、提交 PR 或从 Actions 手动运行，都会执行 `make check`，然后产出 ARM64 和 Intel 两套构建附件，保留 14 天。`make check` 使用明确的 macOS SDK 和 SwiftPM native 构建后端，包含领域检查、性能工具单元测试、发布附件校验测试、隐藏视图采样、本地化和六组菜单/卡片/告警诊断。本地化检查要求英文完整，并核对各语种已有翻译、明确的英文回退、繁体转换与格式参数。测试使用隔离数据，不授权或写入真实硬件。

构建使用 GitHub 的 `macos-26` 托管 runner，明确选择 Xcode 26.6 / macOS 26.5 SDK，并以 macOS 11 为部署目标。Xcode 27 / SwiftPM 会将最低目标抬高到 macOS 12，因此不能用于此发布构建。ARM64 执行原生隔离检查，Intel 为交叉编译包；清单明确记录运行时验证范围。官方 Actions 均固定到完整提交 SHA。

同一份已检查的应用在 macOS 26 与 macOS 27 上用带标题栏的原生窗口渲染浅色和深色场景，保存 PNG，并对比其中 18 个场景的布局。检查覆盖侧栏宽高、起点、底部设置位置和选中态。标题栏和内容区使用相同的中性底色，按浅色和深色分别校验。检查还会核对导航图标的尺寸、模板和着色、内容区透明度以及减少透明度和增强对比度下的控件材质。缺少测量或出现偏移会阻止版本发布。

## 使用 Apple 账号签名和公证官网下载版

在本机使用 Xcode 登录 ShowMac 所属的 Apple Developer 团队。Xcode 的 Developer ID 分发流程需要该团队的证书或云签名权限。Apple Distribution 和 Apple Development 证书无法用于此渠道。密钥保留在 Apple 或本机钥匙串。

1. 在 GitHub Actions 运行 **Build and Release**，保持 `publish=false`，等两种架构和跨系统外观检查全部通过。版本标签触发的工作流只构建和检查。`publish=true` 只发布已经签名并通过公证的草稿。
2. 在与工作流相同的源码提交上，从这一次运行下载两个架构的附件，选择新的工作目录。先设置 `run_id` 为已核对的 Actions 运行编号。以下命令只在本机准备两个带增强运行时的 Xcode 归档。

   ```sh
   set -e
   revision="$(git rev-parse HEAD)"
   input="build/ci-$run_id"
   work="build/signing-$run_id"
   test "$(gh run view "$run_id" --json headSha,conclusion --jq '.headSha + " " + .conclusion')" = "$revision success"
   gh run download "$run_id" --name release-arm64 --dir "$input"
   gh run download "$run_id" --name release-x86_64 --dir "$input"
   python3 scripts/developer_id.py prepare "$input" "$work" --commit "$revision"
   ```

   只使用本仓库已审查的构建产物。准备过程校验版本、提交、包内容和校验值。
3. 确认使用该团队签名后执行下方命令。Xcode 可按需创建云管理的 Developer ID 证书，并将应用提交给 Apple 公证。不会向 App Store 上架。已提交的架构会跳过，单独重试某个未提交架构可追加 `--arch arm64` 或 `--arch x86_64`。

   ```sh
   python3 scripts/developer_id.py submit "$input" "$work" --commit "$revision"
   ```

4. 两个架构获批后，导出带公证票据的应用。验证程序会在 macOS 上对解压后的包检查团队、Developer ID、可信时间戳、增强运行时、公证票据和 Gatekeeper。任一检查失败都不会生成最终的 `signed` 目录。若 Apple 仍在处理，稍后再次运行 `finish`。

   ```sh
   python3 scripts/developer_id.py finish "$input" "$work" --commit "$revision"
   ```

5. 仅将 `$work/signed` 下的八个附件用于新版本发布。同步发布说明中的签名状态，先在 GitHub 建草稿，核对上传大小和 SHA-256 后再发布。不要覆盖旧版本。网站从公开发布页重新下载附件后，在 macOS 上验证并按真实签名状态生成中英文提示。首次下载打开确认与硬件控制授权仍由 macOS 管理。

参考 [Apple Developer ID 证书](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)、[Xcode 云签名](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/) 和 [Apple 公证流程](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。

## 发布已签名的版本

1. 在构建前更新 `Resources/Info.plist` 的版本和构建编号、两份 README、两份安装说明与 `docs/releases/vX.Y.Z.md`。
2. 通过上面的流程得到本地 `$work/signed`。用经过验证的源码提交创建 GitHub 草稿。此前已经发布的版本不再修改。

   ```sh
   version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
   gh release create "v$version" --draft --target "$revision" \
     --title "ShowMac v$version · Intel + Apple Silicon" \
     --notes-file "docs/releases/v$version.md" "$work"/signed/*
   python3 scripts/publish_signed.py
   ```

3. 从经过验证的提交执行 `python3 scripts/publish_signed.py --publish`，或在同一提交上手动运行工作流并勾选 `publish`。两种方式都会重新下载草稿，检查八个附件的大小、SHA-256、来源、团队、时间戳、Gatekeeper 和公证票据，失败时不发布。脚本不接受临时签名包。GitHub 在正式发布时创建版本标签。
4. 重新下载已发布的附件，按 [官网说明](../website/README.md) 构建并部署。不要把本地测试包上传到官网。

## 本地打包与校验

要求工作区干净，输出目录必须不存在：

```sh
THERMALSCOPE_ARCH=arm64 bash scripts/package-release.sh build/releases/local-arm64
THERMALSCOPE_ARCH=x86_64 bash scripts/package-release.sh build/releases/local-intel
```

将两套包各自的 ZIP、INSTALL、manifest 和 SHA256SUMS 文件复制到一个新目录，然后运行：

```sh
python3 scripts/verify-release-assets.py build/releases/pair \
  --version 1.17.4 --commit "$(git rev-parse HEAD)"
```

## Signing and validation scope

CI creates ad-hoc test packages. The release step accepts only Developer ID packages notarized by Apple. No signing credentials are stored in CI. All binaries are checked for signatures, target architecture, SDK stamp and system-only dependencies. Manifests record the source commit, architecture, SDK, builder and workflow URL. Native fixture checks and cross-compiled static checks are distinguished explicitly. This does not replace physical fan-control, older-system, sleep/resume or long-duration validation.

Pushes and pull requests build artifacts only. Tags are build-only. Set publish only for an existing signed draft. Published assets are never overwritten by reruns.

The checks also render fourteen light/dark layouts using the macOS 11/12 control paths on the current runner. A separate matrix renders the exact same checked binary in titled windows on macOS 26 and 27, uploads PNGs and measurements, and blocks publication if sidebar geometry or measured colors drift. This is not old-OS runtime certification; physical-device macOS 11/12 validation remains pending.

Runner references: [macOS 26 software](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md), [Apple deployment targets](https://developer.apple.com/xcode/system-requirements).

import SwiftUI

struct AppUpdateSettings:View {
    @ObservedObject var updates:AppUpdateController
    @Environment(\.consoleLayout) private var layout
    var extraRows=0

    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            if layout.splitSettings {
                about.modifier(SettingsRowSize())
                    .frame(minHeight:layout.settingsRowHeight+CGFloat(extraRows)*(layout.settingsRowHeight+1))
                SettingsDivider()
                HStack(spacing:10) {
                    status
                    Spacer(minLength:0)
                    actions
                }.modifier(SettingsRowSize())
            } else {
                HStack(spacing:12) {
                    about
                    Spacer(minLength:4)
                    actions
                }.padding(.vertical,14)
            }
            SettingsDivider()
            SettingsRow("自动检查更新") {
                Toggle(L("自动检查更新"),isOn:$updates.automaticChecks)
                    .labelsHidden().toggleStyle(.switch).accentColor(Palette.violet)
                    .accessibilityIdentifier("automaticUpdateChecks")
            }.help(L("每天检查一次，仅获取公开版本信息。"))
        }.accessibilityElement(children:.contain).accessibilityIdentifier("appUpdateSettings")
    }

    private var about:some View {
        let size:CGFloat=layout.splitSettings && extraRows==0 ? 34:42
        return Button {AppInfo.showAbout()} label:{
            HStack(spacing:10) {
                if let icon=AppInfo.icon {
                    Image(nsImage:icon).resizable().aspectRatio(contentMode:.fit)
                        .frame(width:size,height:size).accessibilityHidden(true)
                }
                VStack(alignment:.leading,spacing:5) {
                    HStack(spacing:7) {
                        Text("ShowMac").font(AppTypography.body.weight(.semibold))
                        Text(AppInfo.versionLabel).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        if layout.splitSettings {Spacer(minLength:0)}
                        Image(systemName:"info.circle").font(.system(size:14)).foregroundColor(Palette.secondaryText)
                    }
                    if !layout.splitSettings {status}
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityIdentifier("settingsAbout").accessibilityLabel(L("关于ShowMac"))
            .accessibilityValue(layout.splitSettings ? AppInfo.versionLabel:AppInfo.versionLabel+" · "+updates.statusText)
            .help(L("关于ShowMac"))
    }

    private var status:some View {
        HStack(spacing:6) {
            if updates.state == .checking {ProgressView().appControlSize(.mini)}
            Text(updates.statusText).font(layout.splitSettings ? AppTypography.body:AppTypography.caption)
                .foregroundColor(updates.availableVersion == nil ? Palette.secondaryText:Palette.violet)
                .fixedSize(horizontal:false,vertical:true)
        }
    }

    @ViewBuilder private var actions:some View {
        Button(L("检查更新")){updates.checkNow()}
            .buttonStyle(AppChoiceButtonStyle()).fixedSize()
            .disabled(updates.state == .checking).accessibilityIdentifier("checkForUpdates")
            .help(updates.lastCheckedAt.map{L("上次检查")+" · "+DateFormatter.localizedString(from:$0,dateStyle:.short,timeStyle:.short)} ?? L("检查更新"))
        if updates.availableVersion != nil {
            Menu(L("下载…")) {
                Button(L("前往官网下载")){updates.openWebsite()}
                Button(L("前往 GitHub 下载")){updates.openGitHub()}
            }.menuStyle(.borderlessButton).fixedSize().appControlSize(.small)
        }
    }
}

/// Quiet discovery in the existing popover footer; no startup alerts or permissions.
struct AppUpdateBadge:View {
    @ObservedObject var updates:AppUpdateController
    var body:some View {
        if updates.availableVersion != nil {
            Button(L("发现新版本")){updates.showResult()}
                .font(.system(size:11)).foregroundColor(Palette.violet).buttonStyle(.plain)
                .help(updates.statusText)
        }
    }
}

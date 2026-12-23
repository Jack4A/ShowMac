import SwiftUI

/// Only the first visit to Menu & Widgets offers the isolated exercise.
extension DiagnosticNavigation {
    static let practiceKey="didShowDisplayPractice"
    func offerDisplayPractice(defaults:UserDefaults?) {
        guard !didCheckPractice else{return}
        didCheckPractice=true
        showsDisplayPractice=defaults?.bool(forKey:Self.practiceKey) != true
    }
    func markPracticeSeen(defaults:UserDefaults?) {
        if showsDisplayPractice {defaults?.set(true,forKey:Self.practiceKey)}
    }
}

struct DisplayPractice:View {
    let model:AppModel
    @StateObject private var transfer=DisplayTransfer()
    @State private var complete=false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.consoleLayout) private var layout

    private var inside:Bool {transfer.drag?.landing == .end}
    private func finish() {complete=true}
    private func close() {model.navigation.showsDisplayPractice=false}

    var body:some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:6) {
                    AppGlyph(complete ? "checkmark.circle.fill":"hand.draw",tint:complete ? Palette.jade:Palette.accent,size:21)
                    Text(L(complete ? "放好了！":"试试拖拽")).font(.system(size:16,weight:.semibold))
                }
                Text(L(complete ? "拖动可以排序，按 Esc 取消。这次练习不会更改设置。":"把网速拖进虚线框，或点按网速。这里只是练习。"))
                    .font(AppTypography.body).foregroundColor(Palette.secondaryText)
                    .fixedSize(horizontal:false,vertical:true).lineSpacing(2)
            }.frame(minWidth:156,maxWidth:338,alignment:.leading)
            Spacer(minLength:0)
            if complete {
                statusBar
                Button(L("完成"),action:close)
                    .buttonStyle(PrimaryToolStyle()).accessibilityIdentifier("finishDisplayPractice")
            } else {
                HStack(spacing:0) {
                    Button(action:finish) {
                        HStack(spacing:6) {
                            AppGlyph("arrow.up.arrow.down",tint:Palette.jade,size:19)
                            Text(L("网速")).font(AppTypography.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        }.padding(.horizontal,12).frame(height:38).fixedSize(horizontal:true,vertical:false)
                            .appBackground(Palette.surface,in:Capsule())
                            .appOverlay {Capsule().strokeBorder(Palette.jade.opacity(0.45),lineWidth:1)}
                            .opacity(transfer.drag==nil ? 1:0.4)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .displayDrag(transfer,token:"practice",title:L("网速"),symbol:"arrow.up.arrow.down",click:finish)
                        .accessibilityIdentifier("practiceSpeed")
                    PracticeArc(animated:!reduced && transfer.drag==nil)
                        .frame(minWidth:48,maxWidth:118).frame(height:58).allowsHitTesting(false)
                    statusBar
                        .displayDrop(transfer,accepts:{$0=="practice"}) {_ in finish()}
                }.layoutPriority(1)
            }
            if !complete {
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:11,weight:.semibold))
                        .foregroundColor(Palette.secondaryText).frame(width:24,height:24)
                        .appBackground(Palette.inset,in:Circle()).contentShape(Circle())
                }.buttonStyle(.plain).help(L("跳过")).accessibilityLabel(L("跳过"))
                    .accessibilityIdentifier("skipDisplayPractice")
            }
        }.padding(.leading,18).padding(.trailing,12).padding(.vertical,14)
            .frame(maxWidth:.infinity,minHeight:100,alignment:.leading)
            .appBackground {
                RoundedRectangle(cornerRadius:18,style:.continuous).fill(Palette.surface)
                    .appOverlay {
                        RoundedRectangle(cornerRadius:18,style:.continuous)
                            .fill(LinearGradient(gradient:Gradient(colors:[Palette.accent.opacity(0.075),.clear,Palette.jade.opacity(0.055)]),
                                                 startPoint:.topLeading,endPoint:.bottomTrailing))
                    }
            }
            .accessibilityElement(children:.contain)
            .onAppear {model.navigation.markPracticeSeen(defaults:model.isFanControlPreview ? nil:.standard)}
    }

    private var statusBar:some View {
        HStack(spacing:12) {
            ZStack {
                RoundedRectangle(cornerRadius:9).fill(Palette.accent.opacity(inside ? 0.12:0.045))
                if inside || complete {
                    VStack(alignment:.leading,spacing:0) {
                        Text("↑ 124 KB/s")
                        Text("↓ 3.6 MB/s")
                    }.font(.system(size:10,weight:.semibold,design:.rounded)).appMonospacedDigit()
                } else {
                    Image(systemName:"plus").font(.system(size:14,weight:.semibold)).foregroundColor(Palette.accent)
                }
                if !complete {
                    RoundedRectangle(cornerRadius:9).strokeBorder(Palette.accent.opacity(0.8),
                        style:StrokeStyle(lineWidth:1.4,dash:inside ? []:[4,3]))
                }
            }.frame(width:80,height:36).scaleEffect(inside && !reduced ? 1.06:1).displayMotion(inside)
            if layout.width>=752 {
                HStack(spacing:4) {Image(systemName:"cpu");Text("28%")}
            }
            Image(systemName:"wifi")
            Image(systemName:AppSymbols.resolve("battery.75percent"))
        }.font(.system(size:12,weight:.medium)).fixedSize()
            .padding(.leading,8).padding(.trailing,14).padding(.vertical,8)
            .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:14,style:.continuous))
            .accessibilityElement(children:.ignore).accessibilityLabel(L("状态栏预览"))
    }
}

/// Two short passes, then the cursor rests. No timer while the app is hidden.
private struct PracticeArc:View {
    let animated:Bool
    @State private var move=false
    var body:some View {
        GeometryReader {geometry in
            let width=geometry.size.width
            Path {p in
                p.move(to:CGPoint(x:5,y:31))
                p.addQuadCurve(to:CGPoint(x:width-5,y:31),control:CGPoint(x:width/2,y:3))
            }.stroke(Palette.accent.opacity(0.56),style:StrokeStyle(lineWidth:1.5,lineCap:.round,dash:[1,5]))
            if #available(macOS 12,*),animated {
                Image(systemName:"cursorarrow").font(.system(size:18,weight:.semibold))
                    .foregroundColor(Palette.accent)
                    .modifier(GuideFlight(progress:move ? 1:0,width:width))
                    .animation(.easeInOut(duration:1.65).repeatCount(2,autoreverses:false),value:move)
                    .transaction {$0.disablesAnimations=false}
                    .onAppear {move=true}
            } else {
                Image(systemName:"chevron.right").foregroundColor(Palette.accent)
                    .position(x:width-6,y:31)
            }
        }.accessibilityHidden(true)
    }
}

private struct GuideFlight:AnimatableModifier {
    var progress:CGFloat
    var width:CGFloat
    var animatableData:CGFloat {
        get {progress}
        set {progress=newValue}
    }
    func body(content:Content)->some View {
        content.position(x:6+(width-12)*progress,y:40-56*progress*(1-progress))
    }
}

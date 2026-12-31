import AppKit
import SwiftUI

// All mutations, including sliders, use the same validated commands as the
// keyboard and MCP. The preview uses the current draft-free example only.
struct AppearanceView: View {
    @ObservedObject var app: Driver
    let u: CGFloat
    private var style: Appearance { app.appearance }
    @State private var command = ""
    @State private var copied = false
    @State private var agent = AgentPreset.skydive

    var body: some View {
        VStack(spacing: 14*u) {
            HStack(spacing: 14*u) {
                ThreadMark().scaleEffect(u * 1.35).frame(width: 38*u)
                Text(Brand.short).font(.system(size: 26*u, weight: .bold))
                Image(systemName:"chevron.right").foregroundStyle(Color.dim)
                Text(tr("Appearance")).font(.system(size: 24*u, weight: .semibold))
                Spacer()
                action("arrow.counterclockwise", tr("Reset appearance"), "reset", 236) { app.setStyle(";reset") }
                action("book", tr("Command guide"), "guide", 223) { app.editingAppearance = false }
                action("checkmark", tr("Done"), "done", 134, filled:true) { app.closeGuide() }
            }.frame(height: 52*u)
            HStack(spacing: 10*u) {
                Label(tr("Language"),systemImage:"globe").font(.system(size: 19*u, weight: .semibold))
                    .frame(width: 175*u,alignment:.leading)
                ForEach(Language.allCases,id:\.self) { language in
                    let selected = language == style.language
                    action(selected ? "checkmark.circle.fill" : "", language.nativeName, "language." + language.rawValue,
                           183, filled:selected) { app.setStyle(";language " + language.rawValue) }
                }
                Spacer(minLength:0)
            }.padding(.horizontal,20*u).padding(.vertical,13*u).background(Color.card,in: RoundedRectangle(cornerRadius:16*u))
            GeometryReader { space in
                ScrollView {
                    HStack(alignment:.top,spacing:18*u) {
                        card(tr("Colors"),"paintpalette") { colors }
                        card(tr("Panel layout"),"slider.horizontal.3") { layout }
                        card(tr("Live preview"),"rectangle.on.rectangle") { preview }
                    }.frame(minHeight: space.size.height)
                }
            }
            options
            HStack(spacing: 16*u) {
                Image(systemName: "terminal").font(.system(size:21*u)).foregroundStyle(Color.mintAccent)
                TextField(";theme ocean; size 110; width 460",text:$command)
                    .font(.system(size:16*u,design:.monospaced)).textFieldStyle(.plain)
                    .accessibilityLabel(tr("Appearance command")).accessibilityIdentifier("threadbar.settings.command")
                    .onSubmit { applyCommand() }
                    .padding(14*u).background(Color.ink,in: RoundedRectangle(cornerRadius:9*u))
                action("return",tr("Apply"),"apply",135,filled:true) { applyCommand() }
                action(copied ? "checkmark" : "doc.on.doc",copied ? tr("Copied") : tr("Copy settings command"),
                       "copy",310) {
                    app.clipboard.clearContents()
                    copied = app.clipboard.setString(style.command, forType:.string)
                    app.copiedPreset = nil
                    app.guideCopyDone = false
                    app.guideContextDone = false
                }
            }.padding(11*u).background(Color.card,in: RoundedRectangle(cornerRadius:15*u))
            HStack {
                Image(systemName:app.styleFailed ? "exclamationmark.circle" : "checkmark.circle")
                Text(app.styleFeedback.isEmpty ? tr("Changes are saved on this Mac.") : app.styleFeedback)
                    .accessibilityIdentifier("threadbar.settings.feedback")
                Spacer()
                Text("Esc").monospaced()
            }.frame(height:21*u).foregroundStyle(app.styleFailed ? Color.coral : Color.muted)
        }
        .onChange(of:style) { _,_ in copied = false }
        .padding(.horizontal,34*u).padding(.vertical,19*u)
        .font(.system(size:16*u)).lineLimit(1).minimumScaleFactor(0.76)
    }

    private func applyCommand() {
        app.setStyle(command)
        if !app.styleFailed { command = "" }
    }

    private func action(_ glyph:String,_ title:String,_ id:String,_ width:CGFloat,
                        filled:Bool = false,run:@escaping () -> Void) -> some View {
        NativeAction(glyph:glyph,label:title,id:"settings." + id,color:filled ? .ink : .panelText,size:15*u,run:run)
            .frame(width:width*u,height:42*u)
            .background(filled ? Color.mintAccent : Color.panelText.opacity(0.075),in:RoundedRectangle(cornerRadius:10*u))
    }

    private func card<Content:View>(_ title:String,_ symbol:String,@ViewBuilder content:()->Content) -> some View {
        VStack(alignment:.leading, spacing:11*u) {
            Label(title,systemImage:symbol).font(.system(size:21*u,weight:.semibold))
            Divider()
            content()
        }.padding(19*u).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color.card,in:RoundedRectangle(cornerRadius:18*u))
            .overlay(RoundedRectangle(cornerRadius:18*u).strokeBorder(Color.line))
    }

    @ViewBuilder private var colors: some View {
        VStack(spacing:10*u) {
            HStack(spacing:10*u) { preset(.graphite);preset(.ocean) }
            HStack(spacing:10*u) { preset(.plum);preset(.paper) }
        }
        colorRow("background",tr("Background"),style.background)
        colorRow("text",tr("Text"),style.text)
        colorRow("accent",tr("Accent"),style.accent)
        colorRow("alert",tr("Reminders"),style.alert)
        Spacer(minLength:0)
        Text(tr("Use the color wells or enter a hex code below. Low-contrast combinations are blocked."))
            .font(.system(size:15*u)).lineLimit(3).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
    }

    private func preset(_ theme: Appearance.Theme) -> some View {
        Button { app.setStyle(";theme " + theme.rawValue) } label: {
            HStack(spacing:8*u) {
                Circle().fill(Color(rgb:theme.colors[2])).frame(width:15*u)
                Text(theme.title).foregroundStyle(Color(rgb:theme.colors[1])).fontWeight(.semibold)
                Spacer(minLength:0)
                if style.theme == theme { Image(systemName:"checkmark").foregroundStyle(Color(rgb:theme.colors[2])) }
            }.padding(.horizontal,14*u).frame(maxWidth:.infinity).frame(height:52*u)
                .background(Color(rgb:theme.colors[0]),in:RoundedRectangle(cornerRadius:12*u))
                .overlay(RoundedRectangle(cornerRadius:12*u).strokeBorder(style.theme == theme ? Color.mintAccent : Color.line,lineWidth:2*u))
        }.buttonStyle(.plain).accessibilityIdentifier("threadbar.settings.theme." + theme.rawValue)
            .help(";theme " + theme.rawValue)
    }

    private func colorRow(_ key:String,_ label:String,_ hex:String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(hex).font(.system(size:16*u,design:.monospaced)).foregroundStyle(Color.muted)
            ColorPicker(label, selection:Binding(get:{Color(rgb:hex)},set:{ color in
                guard let rgb = NSColor(color).usingColorSpace(.sRGB) else {return}
                let bytes = [rgb.redComponent,rgb.greenComponent,rgb.blueComponent].map{ Int((min(1,max(0,$0))*255).rounded()) }
                app.setStyle(";" + key + String(format:" #%02X%02X%02X",bytes[0],bytes[1],bytes[2]))
            }),supportsOpacity:false).labelsHidden().controlSize(.large)
                .accessibilityIdentifier("threadbar.settings." + key)
        }.frame(height:40*u).help(";" + key + " " + hex)
    }

    @ViewBuilder private var layout: some View {
        slider("width",tr("Width"),style.width,Appearance.widthRange," pt")
        slider("size",tr("Scale"),style.size,Appearance.sizeRange,"%")
        slider("opacity",tr("Opacity"),style.opacity,Appearance.opacityRange,"%")
        slider("radius",tr("Corner radius"),style.radius,Appearance.radiusRange," pt")
        Divider()
        toggle("icons",tr("Always show actions"),style.allIcons,app.toggleTools)
        toggle("notes",tr("Show notes on cards"),style.showNotes,app.toggleNoteVisibility)
        toggle("hints",tr("Suggest linked tasks"),style.hints,app.toggleHints)
    }

    private func toggle(_ key:String,_ label:String,_ value:Bool,_ change:@escaping ()->Void) -> some View {
        Toggle(label,isOn:Binding(get:{value},set:{ if $0 != value { change() } }))
            .toggleStyle(.switch).accessibilityIdentifier("threadbar.settings." + key)
    }

    private var options: some View {
        let idleStops = [0, 60, 120, 300]
        return HStack(spacing: 20*u) {
            toggle("shield", tr("Privacy Shield"), style.shield, app.toggleShield)
            toggle("notch", tr("Notch-Dock strip"), style.notch) { app.setStyle(style.notch ? ";notch off" : ";notch on") }
            toggle("voice", tr("Voice cues"), style.voice) { app.setStyle(style.voice ? ";voice off" : ";voice on") }
            Divider().frame(height: 28*u)
            toggle("skywatch", tr("Skydive watchdog"), style.skyWatch) {
                app.setStyle(style.skyWatch ? ";skywatch off" : ";skywatch on")
            }.help(tr("Uses Accessibility to check Skydive controls only."))
            Picker(tr("Idle stop"), selection: Binding(get: { style.skyIdleStop }, set: { app.setStyle(";skyidle \($0)") })) {
                ForEach(idleStops, id: \.self) { value in
                    Text(value == 0 ? tr("Off") : tr("{0} min", value / 60)).tag(value)
                }
                if !idleStops.contains(style.skyIdleStop) {
                    Text(tr("{0}s", style.skyIdleStop)).tag(style.skyIdleStop)
                }
            }.pickerStyle(.menu).disabled(!style.skyWatch)
                .accessibilityIdentifier("threadbar.settings.skyidle")
        }.controlSize(.small).padding(.horizontal, 20*u).padding(.vertical, 15*u)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 15*u))
    }

    private func slider(_ key:String,_ title:String,_ n:Int,_ range:ClosedRange<Int>,_ unit:String) -> some View {
        VStack(spacing:5*u) {
            HStack {
                Text(title)
                Spacer()
                Text("\(n)" + unit).foregroundStyle(Color.mintAccent).monospacedDigit().fontWeight(.semibold)
            }
            Slider(value: Binding(get:{ Double(n) },set:{ app.setStyle(";\(key) \(Int($0.rounded()))") }),
                   in:Double(range.lowerBound)...Double(range.upperBound),step:1).accessibilityLabel(title)
                .accessibilityIdentifier("threadbar.settings." + key).help(";\(key) \(n)")
        }
    }

    @ViewBuilder private var preview: some View {
        VStack(alignment:.leading,spacing:7*u) {
            HStack {
                Image(systemName:"scope")
                Text(tr("IN FOCUS · #") + "3").fontWeight(.bold)
                Spacer()
                Text("12:07").monospacedDigit()
            }.foregroundStyle(Color.mintAccent).font(.system(size:13*u))
            Text(tr("Review the prototype")).font(.system(size:17*u*CGFloat(style.size)/100,weight:.semibold))
            if style.showNotes { Text(tr("Check spacing and contrast")).foregroundStyle(Color.muted) }
            Divider()
            Label(tr("Return") + " · #2",systemImage:"arrow.uturn.backward.circle.fill").foregroundStyle(Color.coral)
        }.padding(12*u).frame(width:(333+CGFloat(style.width-408)/4)*u,alignment:.leading)
            .background(Color.ink,in:RoundedRectangle(cornerRadius:CGFloat(style.radius)*u))
            .opacity(Double(style.opacity)/100)
        Spacer(minLength:4*u)
        Label(tr("Set up Skydive"),systemImage:"bolt.fill").font(.system(size:19*u,weight:.semibold))
        Picker(tr("Instruction preset"), selection: $agent) {
            ForEach(AgentPreset.allCases) { preset in Text(verbatim: preset.title).tag(preset) }
        }.pickerStyle(.menu).labelsHidden().accessibilityIdentifier("threadbar.settings.preset")
        if agent == .skydive {
            Text(tr("Append the rules to your existing Custom instructions in ChatGPT. Keep your other instructions."))
                .font(.system(size:15*u)).lineLimit(3).fixedSize(horizontal:false,vertical:true).foregroundStyle(Color.muted)
        }
        let didCopy = agent == app.copiedPreset
        let title = agent == .skydive ? tr("Copy Skydive instructions") : tr("Copy rules")
        action(didCopy ? "checkmark" : "doc.on.doc", didCopy ? tr("Copied") : title,
               "rules",385,filled:true) { app.copyPreset(agent); copied = false }
        Text(tr("Appearance command")).fontWeight(.semibold)
        Text(style.command).font(.system(size:13*u,design:.monospaced))
            .foregroundStyle(Color.muted).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
            .textSelection(.enabled).accessibilityIdentifier("threadbar.settings.export")
    }
}

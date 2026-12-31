import AppKit
import SwiftUI

final class CodexWindow: NSPanel {
    weak var owner: Driver?
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let editor = firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "v": editor.pasteAsPlainText(nil)
            case "x": editor.cut(nil)
            case "z": editor.undoManager?.undo()
            default: return super.performKeyEquivalent(with:event)
            }
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func cancelOperation(_ sender: Any?) { owner?.hideCodex() }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            owner?.hideCodex()
        } else { super.sendEvent(event) }
    }
}

extension Driver {
    func codexContext(_ p: CodexPacket) throws -> String {
        switch p.ctx ?? "none" {
        case "none": return ""
        case "focus":
            guard let id = board.current?.id else { throw Problem("no_focus") }
            return board.skyContext(task:id)
        case "task":
            guard let id = p.task, board.items.contains(where: { $0.id == id }) else { throw Problem("task") }
            return board.skyContext(task:id)
        case "board": return board.skyContext()
        case "today" where !board.isMeeting: return board.today(events)
        case "week" where !board.isMeeting: return store.week?.context(board) ?? ""
        case "all" where !board.isMeeting: return board.handoff(weekly:store.week, journal:events)
        default: throw Problem("scope")
        }
    }

    @objc func openCodex() {
        guard ready, dialog == nil, !showCoverIfNeeded() else { return }
        if let window = codexWindow {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(codexEditor)
            return
        }
        closeGuide(restore:false)
        leaveInput(keepVisible:false)
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let w = min(620, area.width-24), h = min(448,area.height-24)
        let x = panel.frame.minX-area.minX >= w+12 ? panel.frame.minX-w-10 : min(area.maxX-w-12, panel.frame.maxX+10)
        let rect = NSRect(x:max(area.minX+12,x), y:max(area.minY+12,min(area.maxY-h-12,panel.frame.maxY-h)),width:w,height:h)
        let window = CodexWindow(contentRect:rect, styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
        window.owner = self
        window.title = "Focus Trail · Codex"
        window.setAccessibilityIdentifier("threadbar.codex.window")
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
        codexWindow = window
        updateWindowSharing()
        codex.owner = self
        let host = NSHostingView(rootView:CodexView(session:codex, meeting:board.isMeeting))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(rect, display:true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(codexEditor)
        codex.begin()
    }

    func hideCodex() {
        codexWindow?.orderOut(nil)
    }

    func closeCodex() {
        guard let window = codexWindow else { return }
        codexWindow = nil
        window.orderOut(nil)
        codex.end()
        window.contentView = nil
        window.close()
    }
}

private struct PacketField: NSViewRepresentable {
    @ObservedObject var session: CodexSession
    final class Field: NSTextField, NSTextFieldDelegate {
        weak var session: CodexSession?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        func controlTextDidChange(_ obj: Notification) { session?.draft = stringValue }
        @objc func submit() {
            session?.draft = stringValue
            session?.submit()
            if let session { stringValue = session.draft }
            window?.makeFirstResponder(self)
        }
    }
    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.session = session
        field.delegate = field
        field.target = field
        field.action = #selector(Field.submit)
        field.cell?.sendsActionOnEndEditing = false
        field.isBezeled = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.focusRingType = .none
        field.font = .monospacedSystemFont(ofSize:14, weight:.medium)
        field.setAccessibilityIdentifier("threadbar.codex.input")
        field.setAccessibilityLabel("Codex JSON")
        field.placeholderString = #"{"id":"a1","q":"…","ctx":"none"}"#
        session.owner?.codexEditor = field
        return field
    }
    func updateNSView(_ f: Field, context: Context) {
        if f.stringValue != session.draft { f.stringValue = session.draft }
        f.placeholderString = session.busy ? tr("Steer Codex") : #"{"id":"a1","q":"…","ctx":"none"}"#
    }
}

private struct CodexView: View {
    @ObservedObject var session: CodexSession
    let meeting: Bool
    @Environment(\.accessibilityReduceMotion) var reduce
    private let mint = Color(hex:0x60EDBE)
    private let blue = Color(hex:0x8ABEFF)
    private let soft = Color(hex:0x9DAFC3)
    private let bg = Color(hex:0x0B1018)
    private var active: Bool { session.busy && session.frozen == nil && session.activeID == session.shown?.id }
    private var badge: Color { session.issue != nil || session.shown?.error != nil ? .coral : session.connection == "ready" ? mint : .amber }

    var body: some View {
        VStack(spacing:12) {
            HStack(spacing:10) {
                Image(systemName:"cpu").font(.system(size:18))
                Text("Codex").font(.system(size:17,weight:.semibold))
                if session.connection == "ready" {
                    Text(session.activeModel).foregroundStyle(soft)
                    Text(session.activeTier.uppercased()).font(.system(size:11,weight:.bold,design:.monospaced))
                        .foregroundStyle(badge).padding(.horizontal,8).padding(.vertical,5)
                        .background(badge.opacity(0.11),in:Capsule())
                }
                Spacer()
                Circle().fill(badge).frame(width:7,height:7)
                Text(session.connection).foregroundStyle(badge).accessibilityIdentifier("threadbar.codex.connection")
            }.frame(height:29).overlay(DragArea())
            .padding(.trailing,66)
            .overlay(alignment:.trailing) {
                HStack(spacing:6) {
                    IconButton("minus", tr("Minimize"), color:soft, id:"codex.minimize") { session.owner?.hideCodex() }
                    IconButton("xmark", tr("Close and forget this chat"), color:soft, id:"codex.close") { session.owner?.closeCodex() }
                }
            }

            HStack(spacing:7) {
                Text("TX").bold().foregroundStyle(blue)
                if let req = session.request {
                    Text(req.ctx ?? "none").foregroundStyle(soft)
                    if let fan = req.fan, fan > 0 { Text("×\(fan)").foregroundStyle(blue) }
                }
                Text(session.query.isEmpty ? #"{"v":1,"ctx":"none","fan":0}"# : session.query)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.white.opacity(0.9))
                Spacer(minLength:2)
                IconButton("chevron.left",tr("Previous packet"),color:soft,id:"codex.prev"){ session.select(-1) }
                    .disabled(session.index <= 0)
                Text("\(session.index+1)/\(session.count)").foregroundStyle(soft)
                IconButton("chevron.right",tr("Next packet"),color:soft,id:"codex.next"){ session.select(1) }
                    .disabled(session.index+1 >= session.count)
            }.padding(.horizontal,10).frame(height:36).background(blue.opacity(0.07),in:RoundedRectangle(cornerRadius:9))

            VStack(spacing:9) {
                HStack(spacing:6) {
                    Text("RX").bold().foregroundStyle(mint)
                    Text(session.shown?.state ?? session.connection).foregroundStyle(badge)
                    if let f = session.shown {
                        Text("· \(f.id) · s\(f.seq)").foregroundStyle(soft).lineLimit(1).truncationMode(.middle)
                        if let ms = f.ms { Text(verbatim:"· \(ms) ms").foregroundStyle(mint).fixedSize() }
                    }
                    Spacer()
                    IconButton("paperplane", tr("Draft answer in Skydive"), color: mint, id: "codex.skydive") {
                        if let answer = session.shown?.a { session.owner?.draftCodexInSkydive(answer) }
                    }.disabled((session.shown?.a ?? "").trimmed.isEmpty)
                    IconButton("bolt.fill",tr("Preview proposed commands in Sky"),color:mint,id:"codex.stage"){
                        session.stage()
                    }.disabled(session.shown?.ops?.isEmpty != false || session.busy)
                    IconButton(session.frozen == nil ? "pause.fill" : "play.fill",tr("Freeze or resume frames"),
                               color:session.frozen == nil ? soft : mint,id:"codex.freeze") {
                        session.frozen = session.frozen == nil ? session.selected : nil
                    }.disabled(session.shown == nil)
                    IconButton("doc.on.doc", tr("Copy packet"),color:soft,id:"codex.copy"){ session.copy() }.disabled(session.shown == nil)
                    NativeAction(glyph:"checkmark",label:"ACK",id:"codex.ack",color:mint) { session.action("codex-ack") }
                        .frame(width:56,height:26).disabled(session.shown?.terminal != true || session.shown?.ack == true)
                    IconButton("stop.fill",tr("Cancel request"),color:.coral,id:"codex.cancel"){session.action("codex-cancel")}.disabled(!session.busy)
                }
                if active, let origin = session.sentAt {
                    TimelineView(.periodic(from:origin,by:reduce ? 1.0 : 0.1)) { tick in
                        let elapsed = max(0,Int(tick.date.timeIntervalSince(origin)*10))
                        VStack(spacing:6) {
                            ProgressRail(date:tick.date, reduced:reduce, tint:mint).frame(height:3)
                            Text(verbatim:"{\"tick\":\(elapsed),\"ms\":\(elapsed*100),\"bytes\":\(session.shown?.data?.utf8.count ?? 0)}")
                                .foregroundStyle(soft).frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }.accessibilityHidden(true)
                } else { Rectangle().fill(mint.opacity(0.22)).frame(height:1) }
                ScrollView {
                    Text(verbatim:session.shown?.json ?? (meeting
                        ? #"{"v":1,"ctx":["none","focus","task","board"],"fan":[0,1,2],"ref":null}"#
                        : #"{"v":1,"ctx":["none","focus","task","board","today","week","all"],"fan":[0,1,2],"ref":null}"#))
                        .textSelection(.enabled).foregroundStyle(mint)
                        .font(.system(size:14,weight:.medium,design:.monospaced)).lineSpacing(4)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .accessibilityIdentifier("threadbar.codex.rx")
                }.id(session.shown?.id)
            }.padding(13).frame(maxHeight:.infinity).background(Color.black.opacity(0.32),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(mint.opacity(0.2)))

            HStack(spacing:8) {
                Menu {
                    ForEach(meeting ? ["none","focus","board"] : ["none","focus","board","today","week","all"],id:\.self) { scope in
                        Button(scope) { session.context = scope }
                    }
                } label: { Text("ctx=\(session.context)") }.frame(width:126).accessibilityIdentifier("threadbar.codex.ctx")
                Menu {
                    ForEach(0...2,id:\.self) { n in Button("fan=\(n)") { session.fan = n } }
                } label: { Text("fan=\(session.fan)") }.frame(width:95).accessibilityIdentifier("threadbar.codex.fan")
                if !session.availableProfiles.isEmpty {
                    Menu {
                        ForEach(session.availableProfiles) { choice in
                            Button("\(choice.id) · \(choice.model) · \(choice.tier)") { session.choose(choice) }
                        }
                    } label: { Text("profile=\(session.profile)") }
                        .frame(width:150).disabled(session.busy).accessibilityIdentifier("threadbar.codex.profile")
                }
                IconButton("arrowshape.turn.up.left",tr("Reply to this packet"),color:session.follow ? mint : soft,
                           id:"codex.ref",selected:session.follow){session.follow.toggle()}
                    .disabled(session.shown?.state != "done")
                Spacer()
                Text(session.status).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(session.issue == nil ? soft : .coral)
                    .help(session.status)
                    .accessibilityIdentifier("threadbar.codex.status")
                if !session.open {
                    IconButton("arrow.clockwise",tr("Retry"),color:mint,id:"codex.retry"){session.begin()}
                }
            }
            HStack(spacing:12) {
                Image(systemName:"chevron.right").foregroundStyle(mint)
                PacketField(session:session).frame(height:21)
                NativeAction(glyph:session.busy ? "arrow.triangle.turn.up.right.diamond" : "arrow.up",
                             label:session.busy ? tr("Steer Codex") : tr("Send to Codex"),
                             id:"codex.send",color:bg,size:16,showsTitle:false){
                    session.submit()
                    session.owner?.codexWindow?.makeFirstResponder(session.owner?.codexEditor)
                }.frame(width:35,height:32).background(mint,in:RoundedRectangle(cornerRadius:9))
                    .disabled(!session.open || session.draft.trimmed.isEmpty)
            }.padding(.horizontal,10).frame(height:50).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(mint.opacity(0.5)))
            Text(tr("Send shares the request and selected context with Codex. JSON overrides the controls."))
                .font(.system(size:11)).foregroundStyle(soft).lineLimit(2).minimumScaleFactor(0.85)
        }.font(.system(size:12,weight:.medium,design:.monospaced)).padding(16)
            .foregroundStyle(Color.white).background(bg,in:RoundedRectangle(cornerRadius:17))
            .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(.white.opacity(0.20)))
            .preferredColorScheme(.dark)
    }
}

private struct ProgressRail: View {
    let date: Date
    let reduced: Bool
    let tint: Color
    var body: some View {
        Canvas { ctx, size in
            let step = size.width / 64
            let position = Int(date.timeIntervalSinceReferenceDate * 10) % 64
            for i in 0..<64 {
                let intensity = reduced ? 0.45 : 0.13 + 0.87 * max(0, 1-Double((position+64-i)%64)/16)
                ctx.fill(Path(CGRect(x:CGFloat(i)*step,y:0,width:max(1,step-2),height:size.height)),with:.color(tint.opacity(intensity)))
            }
        }
    }
}

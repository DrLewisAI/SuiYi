import AppKit
import SwiftUI

/// Isolated, invisible AppKit panel. Synthetic replies only.
@main @MainActor enum CheckPanelLayout {
    private final class Scratch: MarkedTarget {
        let view=NSTextView(frame:NSRect(x:0,y:0,width:620,height:120))
        var editingClientID:ObjectIdentifier? {ObjectIdentifier(view)}
        var selection:NSRange {view.selectedRange()}
        var marked:NSRange {view.markedRange()}
        var usesWebPreview:Bool {true}
        var writes=0
        func markTranslation(_ text:String){preconditionFailure("Unexpected host mark")}
        func insertOutput(_ text:String) {
            writes+=1
            view.insertText(text,replacementRange:NSRange(location:NSNotFound,length:0))
        }
    }
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard let screen=NSScreen.main else { fatalError("GUI session required") }
        let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let target=Scratch()
        let session=InputSession(owner:nil,target:target), m=session.model
        precondition(m.usesRime && WritingSettings().manual)
        session.live.local={_ in throw TranslationIssue.localError}
        session.live.previewDevice={_ in throw TranslationIssue.localError}
        let prefs=folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
        m.typingPreferences=MacTyping(directory:prefs)
        defer {
            session.close()
            try? FileManager.default.removeItem(at:prefs)
        }
        var requests=0
        m.remote={ job in
            requests+=1
            let line=job.previousTranslation == nil ? "Sounds good." :
                "I'll check with the team about the delivery date and the shipping costs, then get back to you with the details as soon as I hear from them."
            return [Suggestion(text:line,meaning:"")]
        }
        m.changeMode(.translate)
        m.setEngine(.apple)
        if session.autoTranslate {session.toggleAutomatic()}
        precondition(session.liveMode && !session.autoTranslate && !session.usingSubscription)
        let panel=CandidatePanel(session:session)
        panel.alphaValue=0
        let rect=screen.visibleFrame
        let anchor=NSRect(x:rect.midX-160,y:rect.minY+190,width:2,height:18)
        panel.present(near:anchor)
        defer {panel.orderOut(nil)}
        func sample(_ name:String) -> NSRect {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.22))
            let r=panel.frame
            print("\(name) \(Int(r.width))×\(Int(r.height)) y=\(Int(r.minY))")
            fflush(stdout)
            let view=panel.contentView!
            view.layoutSubtreeIfNeeded()
            let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
            return r
        }
        let empty=sample("empty")
        for c in "nihao" { precondition(session.process(.init(code:-1,text:String(c),modifiers:0))) }
        let spelling=sample("spelling")
        precondition(m.roman=="nihao" && m.candidates.first?.text=="你好")
        precondition(session.process(.init(code:49,text:" ",modifiers:0)))
        let picked=sample("picked")
        m.reset()
        for c in "fa" { precondition(session.process(.init(code:-1,text:String(c),modifiers:0))) }
        let fa=sample("fa")
        precondition(m.candidates.first?.text=="发" && fa==empty)
        precondition(session.process(.init(code:49,text:" ",modifiers:0)))
        precondition(m.draft=="发" && m.roman.isEmpty)
        let short=sample("one")
        m.insertPaste(String(repeating:"你好",count:42))
        let long=sample("long")
        m.reset()
        m.setEngine(.helium)
        m.insertPaste("那就这么定了。")
        let restored=sample("restored")
        session.toggleEnginePicker()
        let expanded=sample("models")
        session.toggleEnginePicker()
        precondition(requests==0)
        session.request()
        for _ in 0..<100 where !session.live.ready {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.035))}
        let ready=sample("translated")
        precondition(session.live.ready && requests==1)
        session.changeWording()
        for _ in 0..<100 where session.live.rephrasing {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.035))}
        let alternate=sample("alternate")
        precondition(session.live.wordingCount==2 && requests==2)
        precondition(m.browseWording(session.live,by:-1))
        let back=sample("previous")
        panel.present(near:NSRect(x:rect.maxX-5,y:rect.maxY-70,width:2,height:18))
        let edge=sample("edge")
        precondition(empty.width <= 436 && empty.height <= 168 && empty.height >= 128)
        precondition([spelling,picked,short,restored,ready,back].allSatisfy{$0==empty}, "Short input moved")
        precondition(long.height>short.height && long.height<215 && long.minY==short.minY)
        precondition(alternate.height>short.height && alternate.height<215 && alternate.minY==short.minY)
        precondition(expanded.height>short.height && expanded.minY==short.minY)
        precondition(rect.contains(edge) && edge.maxY<rect.maxY-70)
        precondition(target.writes==0 && requests==2)
        session.releasedSpace()
        precondition(session.process(.init(code:49,text:" ",modifiers:0)))
        precondition(target.view.string=="Sounds good." && target.writes==1)
        precondition(!session.finishEnglish() && target.writes==1 && requests==2)
        print("PASS short panel, Rime spelling, wrapping, model picker, history, screen edge and single commit")
    }
}

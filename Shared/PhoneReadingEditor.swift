#if os(iOS)
import SwiftUI
import UIKit
import CoreText

/// A display-only text surface. Drawing and hit-testing use the same
/// Core Text line so a caret can never take focus from the outside editor.
struct PhoneReadingEditor: UIViewRepresentable {
    let model: Composer
    func makeUIView(context: Context) -> Line { Line(frame:.zero) }
    func updateUIView(_ line:Line,context:Context) { line.bind(model) }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:Line,context:Context) -> CGSize? {
        guard let w=proposal.width, let h=proposal.height, w.isFinite, h.isFinite else { return nil }
        return CGSize(width:w,height:h)
    }

    final class Line: UIView {
        private weak var model: Composer?
        private var rendered = NSAttributedString(string:"")
        private var raw = ""
        private var reading = ""
        private var draft = ""
        private var base = 0
        private var stops:[CGFloat] = [0]
        private var offset:CGFloat = 0
        private var caret = 0
        private var contentWidth:CGFloat = 0
        private var limit = 0
        private var lastWidth:CGFloat = 0
        private var following = true
        private var font = UIFont.systemFont(ofSize:18,weight:.medium)
        private var editingDraft = false

        override init(frame:CGRect) {
            super.init(frame:frame)
            isOpaque=false
            clipsToBounds=true
            isAccessibilityElement=true
            accessibilityTraits = [.staticText,.adjustable]
            accessibilityHint="点按、拖动或上下轻扫可移动光标"
            setContentHuggingPriority(.defaultLow,for:.horizontal)
            setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        }
        required init?(coder:NSCoder) {nil}

        func bind(_ c:Composer) {
            model=c
            let source=c.isDraft ? c.draft:""
            let start = c.isDraft && !c.roman.isEmpty ? c.beforeCursor.utf16.count:0
            let maxTail=c.roman.isEmpty ? source.count : c.editablePhoneCount
            if raw != c.roman || reading != c.reading || draft != source || base != start ||
                limit != maxTail || editingDraft != c.isDraft {
                raw=c.roman
                reading=c.reading
                draft=source
                editingDraft=c.isDraft
                base=start
                limit=maxTail
                rebuild(c)
            }
            let next=min(raw.isEmpty ? c.trailingCount:c.phoneTail,stops.count-1)
            following = following || caret != next
            caret=next
            accessibilityIdentifier=c.isDraft ? "draft":"phone-spelling"
            accessibilityLabel=c.isDraft ? c.beforeCursor+c.phoneReading+c.afterCursor:c.phoneReading
            setNeedsDisplay()
        }

        private func rebuild(_ c:Composer) {
            font = .systemFont(ofSize:editingDraft ? 16:18,weight:.medium)
            let display = editingDraft ? c.beforeCursor+reading+c.afterCursor : reading
            let flat = display.unicodeScalars.map { CharacterSet.newlines.contains($0) ? " " : String($0) }.joined()
            let text=NSMutableAttributedString(string:flat,attributes:[
                .font:font,.foregroundColor:UIColor(Color.ink),.ligature:0])
            if editingDraft && !reading.isEmpty {
                text.addAttribute(.foregroundColor,value:UIColor(Color.jade),
                                  range:NSRange(location:base,length:reading.utf16.count))
            }
            rendered=text
            let line = CTLineCreateWithAttributedString(text)
            contentWidth=CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
            func point(_ i:Int)->CGFloat { CTLineGetOffsetForStringIndex(line,i,nil) }
            if raw.isEmpty {
                // Stops are grapheme boundaries; a family emoji is one edit.
                var index=draft.utf16.count
                stops=[point(index)]
                for ch in draft.reversed() {
                    index-=ch.utf16.count
                    stops.append(point(index))
                }
            } else {
                // The locked prefix and the spaces added by Rime do not
                // consume keystrokes. Only expose the remaining reading.
                var index=base+reading.utf16.count
                stops=[point(index)]
                for ch in reading.unicodeScalars.reversed() where stops.count<=limit {
                    index-=ch.utf16.count
                    if ch != " " { stops.append(point(index)) }
                }
            }
            following=true
        }

        override func draw(_ rect:CGRect) {
            guard bounds.width>8, stops.indices.contains(caret) else {return}
            let x=stops[caret]
            if following || lastWidth != bounds.width {
                if x-offset>bounds.width-7 {offset=x-bounds.width+7}
                if x-offset<4 {offset=x-4}
                lastWidth=bounds.width
                following=false
            }
            offset=min(max(0,contentWidth-bounds.width+7),max(0,offset))
            rendered.draw(at:.init(x:2-offset,y:(bounds.height-font.lineHeight)/2))
            UIColor(Color.jade).setFill()
            UIRectFill(CGRect(x:2+x-offset,y:bounds.midY-10,width:1.8,height:20))
        }
        func move(to point:CGPoint) {
            guard let model, model.roman==raw, model.reading==reading,model.isDraft==editingDraft,
                  (!editingDraft || model.draft==draft) else {return}
            let x=min(bounds.width,max(0,point.x))-2+offset
            let index=stops.indices.min {abs(stops[$0]-x)<abs(stops[$1]-x)} ?? 0
            if raw.isEmpty {model.placeDraftCaret(at:draft.count-index)}
            else {model.placePhoneCaret(tail:index)}
            bind(model)
        }
        override func accessibilityIncrement() {model?.slidePhoneCaret(1)}
        override func accessibilityDecrement() {model?.slidePhoneCaret(-1)}
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
            if let t=touches.first {move(to:t.location(in:self))}
        }
        override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
            if let t=touches.first {move(to:t.location(in:self))}
        }
    }
}
#endif

import SwiftUI
import UIKit

/// The playground mirrors the insertion point of a real host. All offsets
/// stored here count Characters, not UTF-16. No access to other documents.
@MainActor @Observable final class PhoneSample {
    private(set) var text = ""
    private(set) var caret = 0
    func clear() { text="";caret=0 }
    func place(_ offset:Int) { caret=min(text.count,max(0,offset)) }
    func move(_ delta:Int) { place(caret+delta) }
    func insert(_ value:String) {
        let location=text.index(text.startIndex,offsetBy:caret)
        let suffix=text[location...].count
        text.insert(contentsOf:value,at:location)
        place(text.count-suffix)
    }
    func erase() {
        guard caret>0 else {return}
        text.remove(at:text.index(text.startIndex,offsetBy:caret-1))
        place(caret-1)
    }
    func display(_ marked:String)->String {
        guard !marked.isEmpty else {return text}
        return String(text.prefix(caret))+marked+String(text.dropFirst(caret))
    }
}

struct PracticeText: UIViewRepresentable {
    let model:PhoneSample
    let preview:String
    let interactive:Bool
    func makeUIView(context:Context)->Surface { Surface(frame:.zero) }
    func updateUIView(_ ui:Surface,context:Context) { ui.bind(model,preview:preview,interactive:interactive) }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:Surface,context:Context)->CGSize? {
        guard let w=proposal.width, let h=proposal.height,w.isFinite,h.isFinite else{return nil}
        return CGSize(width:w,height:h)
    }

    final class Surface:UIView {
        private let textView=UITextView()
        private let marker=UIView()
        private weak var sample:PhoneSample?
        private var modelOffset = 0
        private var lastText:String?
        private var lastPreview:String?
        private var lastWidth:CGFloat = 0
        private var interactive = true
        private var shouldScroll=true
        override init(frame:CGRect) {
            super.init(frame:frame)
            isAccessibilityElement=true
            accessibilityIdentifier="output"
            accessibilityTraits = .staticText
            textView.backgroundColor = .clear
            textView.isEditable=false
            textView.isSelectable=true
            textView.textContainerInset=UIEdgeInsets(top:4,left:1,bottom:5,right:4)
            textView.textContainer.lineFragmentPadding=0
            textView.alwaysBounceVertical=false
            textView.showsVerticalScrollIndicator=true
            textView.tintColor=UIColor(Color.jade)
            let tap=UITapGestureRecognizer(target:self,action:#selector(didTap(_:)))
            tap.cancelsTouchesInView=false
            textView.addGestureRecognizer(tap)
            marker.backgroundColor=UIColor(Color.jade)
            marker.isUserInteractionEnabled=false
            marker.layer.cornerRadius=1
            addSubview(textView)
            textView.addSubview(marker)
        }
        required init?(coder:NSCoder) {nil}
        func bind(_ sample:PhoneSample,preview:String,interactive:Bool) {
            self.sample=sample
            self.interactive=interactive
            let value=sample.display(preview)
            let start=sample.text.prefix(sample.caret).utf16.count
            guard lastText != value || lastPreview != preview || modelOffset != start else {return}
            lastText=value
            lastPreview=preview
            modelOffset=start
            let paragraph=NSMutableParagraphStyle()
            paragraph.lineSpacing=5
            let line=NSMutableAttributedString(string:value,attributes:[
                .font:UIFont.systemFont(ofSize:21,weight:.regular),
                .foregroundColor:UIColor(Color.ink),.paragraphStyle:paragraph])
            if !preview.isEmpty {
                line.addAttributes([.foregroundColor:UIColor(Color.jade),.underlineStyle:NSUnderlineStyle.single.rawValue],
                                   range:NSRange(location:start,length:preview.utf16.count))
            }
            textView.attributedText=line
            accessibilityLabel=value
            shouldScroll=true
            setNeedsLayout()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            textView.frame=bounds
            textView.layoutIfNeeded()
            let offset=modelOffset+(lastPreview?.utf16.count ?? 0)
            guard let p=textView.position(from:textView.beginningOfDocument,offset:offset) else {marker.isHidden=true;return}
            let rect=textView.caretRect(for:p)
            marker.isHidden=rect.isNull || rect.isInfinite
            if !marker.isHidden {
                marker.frame=CGRect(x:rect.minX,y:rect.minY,width:2,height:rect.height)
                if shouldScroll || lastWidth != bounds.width {
                    shouldScroll=false
                    lastWidth=bounds.width
                    textView.scrollRectToVisible(rect.insetBy(dx:0,dy:-3),animated:false)
                }
            }
        }
        @objc private func didTap(_ tap:UITapGestureRecognizer) {
            guard interactive, let sample, sample.text==lastText,
                  let position=textView.closestPosition(to:tap.location(in:textView)) else {return}
            let n=textView.offset(from:textView.beginningOfDocument,to:position)
            guard (0...sample.text.utf16.count).contains(n),
                  let i=String.Index(utf16Offset:n,in:sample.text).samePosition(in:sample.text) else {return}
            sample.place(sample.text.distance(from:sample.text.startIndex,to:i))
        }
    }
}

import SwiftUI

/// These controls only select text held by this draft. Generation has its
/// own separate button, so reaching the end cannot trigger a paid request.
struct WordingPager: View {
    let model: Composer
    let live: LiveEnglish
    var didSelect: () -> Void = {}
    #if os(iOS)
    private let size: CGFloat = 44
    #else
    private let size: CGFloat = 23
    #endif

    var body: some View {
        HStack(spacing:0) {
            arrow(-1)
            Text(live.wordingPosition)
                .font(.system(size:12,weight:.semibold).monospacedDigit())
                .foregroundStyle(Color.ink)
                .fixedSize()
                .accessibilityIdentifier("wording-position")
                .accessibilityLabel("第 \(live.wordingIndex+1) 版，共 \(live.wordingCount) 版")
            arrow(1)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal:true,vertical:false)
        .background(Color.cap.opacity(0.65),in:.rect(cornerRadius:8))
    }

    private func arrow(_ step:Int) -> some View {
        let forward = step > 0
        let enabled = forward ? live.wordingIndex+1 < live.wordingCount : live.wordingIndex > 0
        return Button {
            if model.browseWording(live,by:step) { didSelect() }
        } label: {
            Image(systemName:forward ? "chevron.right" : "chevron.left")
                .font(.system(size:size*0.21+6,weight:.semibold))
                #if os(iOS)
                .frame(width:size).frame(maxHeight:.infinity)
                #else
                .frame(width:size,height:size)
                #endif
                .contentShape(Rectangle())
        }.disabled(!enabled)
         .accessibilityLabel(forward ? "下一版译文" : "上一版译文")
         .accessibilityIdentifier(forward ? "wording-next" : "wording-previous")
         .foregroundStyle(enabled ? Color.jade : Color.mutedInk.opacity(0.4))
    }
}

#if os(iOS)
import UIKit

/// A horizontal browse gesture must not trigger the adjacent tap-to-insert
/// action. Long previews scroll vertically without moving the letter rows.
struct PhoneWordingPreview: UIViewRepresentable {
    let model: Composer
    let live: LiveEnglish
    let compact: Bool
    func makeUIView(context:Context) -> Preview { Preview(frame:.zero) }
    func updateUIView(_ view:Preview, context:Context) {
        view.update(model:model,live:live,line:live.text,index:live.wordingIndex,compact:compact)
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:Preview,context:Context) -> CGSize? {
        guard let w=proposal.width, let h=proposal.height, w.isFinite, h.isFinite else { return nil }
        return CGSize(width:w,height:h)
    }

    final class Preview: UIView, UIGestureRecognizerDelegate {
        private weak var model: Composer?
        private weak var live: LiveEnglish?
        private let scroll = UIScrollView()
        private let label = UILabel()
        private let pan = UIPanGestureRecognizer()
        private var displayedIndex = -1
        private var gestureStart = -1

        override init(frame:CGRect) {
            super.init(frame:frame)
            isAccessibilityElement = true
            accessibilityIdentifier = "live-translation"
            accessibilityTraits = [.button]
            accessibilityHint = "轻点填入，左右滑动切换版本，上下滑动查看长译文"
            label.numberOfLines = 0
            label.textColor = UIColor(Color.ink)
            scroll.alwaysBounceHorizontal = false
            scroll.isDirectionalLockEnabled = true
            scroll.contentInsetAdjustmentBehavior = .never
            addSubview(scroll)
            scroll.addSubview(label)
            pan.addTarget(self,action:#selector(browse(_:)))
            pan.delegate = self
            addGestureRecognizer(pan)
            let tap = UITapGestureRecognizer(target:self,action:#selector(commit))
            tap.require(toFail:pan)
            tap.require(toFail:scroll.panGestureRecognizer)
            addGestureRecognizer(tap)
        }
        required init?(coder:NSCoder) { nil }
        func update(model:Composer,live:LiveEnglish,line:String,index:Int,compact:Bool) {
            self.model = model
            self.live = live
            let changed = displayedIndex != index || label.text != line
            displayedIndex = index
            label.font = .systemFont(ofSize:compact ? 14 : 15,weight:.medium)
            label.text = line
            accessibilityLabel = line
            setNeedsLayout()
            if changed { scroll.setContentOffset(.zero,animated:false) }
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            scroll.frame = bounds
            let width = max(1,bounds.width-5)
            let height = ceil(label.sizeThatFits(.init(width:width,height:.greatestFiniteMagnitude)).height)
            label.frame = CGRect(x:0,y:max(0,(bounds.height-height)/2),width:width,height:height)
            scroll.contentSize = CGSize(width:bounds.width,height:max(bounds.height,height))
        }
        override func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer) -> Bool {
            if gestureRecognizer === pan {
                let delta = pan.velocity(in:self)
                return abs(delta.x)>abs(delta.y)
            }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other:UIGestureRecognizer) -> Bool {
            gestureRecognizer === pan && other === scroll.panGestureRecognizer
        }
        @objc private func browse(_ g:UIPanGestureRecognizer) {
            if g.state == .began { gestureStart = displayedIndex }
            guard g.state == .ended, let live, gestureStart == live.wordingIndex else { return }
            let offset = g.translation(in:self)
            guard abs(offset.x)>26, abs(offset.x)>abs(offset.y) else { return }
            model?.browseWording(live,by:offset.x < 0 ? 1 : -1)
        }
        @objc private func commit() { _ = accessibilityActivate() }
        override func accessibilityActivate() -> Bool {
            guard let model, let live, model.canChangeWording(live), live.wordingIndex == displayedIndex,
                  live.text == label.text else { return false }
            model.acceptPhoneLive()
            return true
        }
    }
}
#endif

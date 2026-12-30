#if os(macOS)
import AppKit
import SwiftUI

/// TextKit is used for both display and hit-testing. This is deliberately not
/// a text field: the real editor must stay first responder for IMK clients.
struct MacDraftEditor: NSViewRepresentable {
    let model: Composer
    var lines = 4
    var didEdit: () -> Void = {}

    func makeNSView(context:Context) -> DraftSurface { DraftSurface() }
    func updateNSView(_ view:DraftSurface, context:Context) {
        view.bind(model,lines:lines,didEdit:didEdit)
    }
    func sizeThatFits(_ proposal:ProposedViewSize, nsView view:DraftSurface, context:Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 8 else { return nil }
        return CGSize(width:width, height:view.measuredHeight(width:width))
    }
}

@MainActor final class DraftSurface: NSView {
    private let storage = NSTextStorage()
    private let manager = NSLayoutManager()
    private let box = NSTextContainer(size:CGSize(width:400,height:100000))
    private var offsets = [0]
    private var clickStops = [NSRect]()
    private var insertion = 0
    private var spelling = 0..<0
    private var selection = 0..<0
    private var maxLines = 4
    private var scroll: CGFloat = 0
    private var dragStart: Int?
    private weak var model: Composer?
    private var didEdit: () -> Void = {}
    private var needsFollow = true
    private let margin: CGFloat = 3
    private let font = NSFont.systemFont(ofSize:16,weight:.regular)
    private let lineSpacing: CGFloat = 2
    private var lineHeight: CGFloat { ceil(manager.defaultLineHeight(for:font)) + lineSpacing }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.iBeam) }

    override init(frame:NSRect) {
        super.init(frame:frame)
        box.lineFragmentPadding = 0
        manager.addTextContainer(box)
        storage.addLayoutManager(manager)
        manager.allowsNonContiguousLayout = false
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityIdentifier("draft")
        setAccessibilityLabel("原文，点击定位，拖动选字")
        toolTip = "点击移动光标，拖动选字，双击选词"
    }
    required init?(coder:NSCoder) { nil }

    func bind(_ m:Composer,lines:Int,didEdit:@escaping ()->Void) {
        model = m
        self.didEdit = didEdit
        maxLines = lines
        let before = m.beforeCursor, pending = m.displayedSpelling
        let display = before + pending + m.afterCursor
        let range = before.count..<(before.count+pending.count)
        let caret = max(0,range.upperBound-m.spellingTail)
        let selected = pending.isEmpty ? m.selectionInDraft : caret..<caret
        needsFollow = needsFollow || caret != insertion || storage.string != display
        if storage.string != display || spelling != range { clickStops.removeAll(keepingCapacity:true) }
        spelling = range
        insertion = caret
        selection = selected
        if storage.string != display {
            offsets = [0]
            for c in display { offsets.append(offsets.last! + c.utf16.count) }
        }
        let para = NSMutableParagraphStyle()
        para.lineSpacing = lineSpacing
        para.lineBreakMode = .byCharWrapping
        let string = NSMutableAttributedString(string:display,attributes:[
            .font:font, .foregroundColor:NSColor(Color.ink), .paragraphStyle:para, .ligature:0
        ])
        if !range.isEmpty {
            string.addAttributes([.foregroundColor:NSColor(Color.jade),.font:NSFont.systemFont(ofSize:16,weight:.semibold),
                                  .underlineStyle:NSUnderlineStyle.single.rawValue],range:utf16Range(range))
        }
        if !selected.isEmpty {
            string.addAttribute(.backgroundColor,value:NSColor(Color.jade).withAlphaComponent(0.22),
                                range:utf16Range(selected))
        }
        storage.setAttributedString(string)
        setAccessibilityValue(display)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private func index(_ position:Int) -> Int {
        min(offsets.count-1,max(0,position))
    }
    private func utf16Range(_ r:Range<Int>) -> NSRange {
        let start = offsets[index(r.lowerBound)], end = offsets[index(r.upperBound)]
        return NSRange(location:start,length:end-start)
    }
    private func layoutText(width:CGFloat) {
        let w = max(1,width-2*margin)
        if abs(box.size.width - w) > 0.1 {
            clickStops.removeAll(keepingCapacity:true)
            box.size = NSSize(width:w,height:100000)
        }
        manager.ensureLayout(for:box)
    }
    private var fullHeight: CGFloat {
        max(lineHeight,ceil(manager.usedRect(for:box).maxY),ceil(manager.extraLineFragmentRect.maxY))
    }
    func measuredHeight(width:CGFloat) -> CGFloat {
        layoutText(width:width)
        // TextKit adds spacing between lines but never below the last one.
        return min(lineHeight*CGFloat(maxLines) - lineSpacing,fullHeight) + 4
    }
    private func caretBox(_ offset:Int) -> NSRect {
        let pos = offsets[index(offset)]
        if storage.length == 0 { return .init(x:0,y:0,width:1.7,height:lineHeight-2) }
        if pos == storage.length, manager.extraLineFragmentRect.height > 0 {
            let line = manager.extraLineFragmentRect
            return .init(x:line.minX,y:line.minY,width:1.7,height:max(line.height-2,15))
        }
        let glyph = manager.glyphIndexForCharacter(at:min(storage.length-1,pos))
        let line = manager.lineFragmentUsedRect(forGlyphAt:glyph,effectiveRange:nil)
        let x = pos == storage.length ? line.maxX :
            manager.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil).minX + manager.location(forGlyphAt:glyph).x
        return .init(x:x,y:line.minY,width:1.7,height:max(line.height-2,15))
    }
    private var maximumScroll: CGFloat { max(0,fullHeight+4-bounds.height) }

    override func draw(_ dirtyRect:NSRect) {
        layoutText(width:bounds.width)
        let caret = caretBox(insertion)
        if needsFollow {
            if caret.minY < scroll { scroll = caret.minY }
            if caret.maxY > scroll + bounds.height - 4 {
                // Scroll by whole rows when following the caret. Keep wheel motion continuous.
                let overflow = caret.maxY - bounds.height + 4
                scroll = min(caret.minY,ceil(overflow / lineHeight) * lineHeight)
            }
            needsFollow = false
        }
        scroll = min(maximumScroll,max(0,scroll))
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:bounds).addClip()
        let point = NSPoint(x:margin,y:2-scroll)
        let visible = manager.glyphRange(forBoundingRect:bounds.offsetBy(dx:-point.x,dy:-point.y),in:box)
        manager.drawBackground(forGlyphRange:visible,at:point)
        manager.drawGlyphs(forGlyphRange:visible,at:point)
        if selection.isEmpty {
            NSColor(Color.jade).setFill()
            caret.offsetBy(dx:point.x,dy:point.y).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    override func scrollWheel(with event:NSEvent) {
        guard maximumScroll > 0 else { super.scrollWheel(with:event);return }
        scroll = min(maximumScroll,max(0,scroll-event.scrollingDeltaY*(event.hasPreciseScrollingDeltas ? 1:lineHeight)))
        needsDisplay = true
    }

    /// Character offsets in the model, not UTF-16 positions within an emoji.
    func hit(_ local:NSPoint) -> Int {
        layoutText(width:bounds.width)
        if storage.length == 0 { return 0 }
        let p = NSPoint(x:max(0,local.x-margin),y:max(0,local.y+scroll-2))
        if p.y >= fullHeight { return offsets.count-1 }
        // The trailing half of a newline is reported on the next line by
        // the characterIndex API. Compare actual glyph insertion rectangles
        // on the tapped line instead. Build them lazily, only on a click.
        if clickStops.isEmpty { clickStops = offsets.indices.map { caretBox($0) } }
        var best = 0, dy = CGFloat.greatestFiniteMagnitude, dx = dy
        for (i,stop) in clickStops.enumerated() {
            let vertical = abs(stop.midY-p.y), horizontal = abs(stop.minX-p.x)
            if vertical < dy - 0.1 || (abs(vertical-dy) < 0.1 && horizontal < dx) {
                best = i
                dy = vertical
                dx = horizontal
            }
        }
        return best
    }
    func pointForInsertion(_ offset:Int) -> NSPoint {
        layoutText(width:bounds.width)
        let box = caretBox(offset)
        return .init(x:box.minX+margin,y:box.midY+2-scroll)
    }

    func point(at position:Int,extend:Bool = false,word:Bool = false) {
        guard let m = model, m.isDraft, !m.busy else { return }
        var place = index(position)
        if !m.roman.isEmpty {
            if place >= spelling.lowerBound && place <= spelling.upperBound {
                m.pointInSpelling(place-spelling.lowerBound)
                dragStart = nil
                needsFollow = true
                return
            }
            // Never implicitly confirm a private term or send it to a model.
            // Move the unconfirmed spelling with the insertion point.
            if place > spelling.upperBound { place += m.selectionInDraft.count - spelling.count }
            let start = m.selectionInDraft.lowerBound
            if place == start { return }
            m.movePendingSpelling(to:place)
            didEdit()
            dragStart = nil
            needsFollow = true
            return
        }
        if word, !m.draft.isEmpty {
            let r = storage.doubleClick(at:min(storage.length-1,offsets[place]))
            if let a = offsets.firstIndex(of:r.location),let b = offsets.firstIndex(of:NSMaxRange(r)), b>a {
                m.selectDraft(from:a,to:b)
                dragStart = a
                return
            }
        }
        dragStart = extend ? m.draftAnchor ?? m.insertion : place
        m.selectDraft(from:dragStart ?? place,to:place)
        needsFollow = true
    }
    override func mouseDown(with event:NSEvent) {
        point(at:hit(convert(event.locationInWindow,from:nil)),extend:event.modifierFlags.contains(.shift),word:event.clickCount>=2)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let start = dragStart, let m = model, m.roman.isEmpty else { return }
        let p = convert(event.locationInWindow,from:nil)
        if p.y < 0 { scroll = max(0,scroll - lineHeight) }
        if p.y > bounds.height { scroll = min(maximumScroll,scroll + lineHeight) }
        m.selectDraft(from:start,to:hit(p))
        needsFollow = true
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) { dragStart = nil }
}
#endif

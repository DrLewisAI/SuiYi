import AppKit
import SwiftUI

/// The Chinese strip is separate from the translation editor. It is reused for
/// successive commits, never becomes key, and sizes itself to the actual words.
@MainActor
final class ChineseCandidatePanel: NSPanel {
    private let strip = ChineseStrip()
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .init(x: 0, y: 0, width: 260, height: 38),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hasShadow = true
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        isFloatingPanel = true
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        contentView = strip
    }

    func present(_ session: InputSession, near caret: NSRect) {
        var target = caret
        let screens = NSScreen.screens
        if target == .zero || !target.minX.isFinite || !target.minY.isFinite ||
             !screens.contains(where: { $0.frame.contains(target.origin) }) {
            target = NSRect(origin: NSEvent.mouseLocation, size: .init(width: 1, height: 18))
        }
        guard let screen = screens.first(where: { $0.frame.contains(target.origin) }) ?? NSScreen.main else { return }
        let room = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let size = strip.configure(session, limit: min(room.width, 700))
        let x = max(room.minX, min(target.minX - 5, room.maxX - size.width))
        let below = target.minY - size.height - 5
        let y = below >= room.minY ? below : min(room.maxY - size.height, target.maxY + 5)
        let next = NSRect(origin: .init(x: round(x), y: round(y)), size: size)
        if next != frame { setFrame(next, display: false) }
        strip.needsDisplay = true
        if !isVisible { orderFrontRegardless() }
    }
}

@MainActor
final class ChineseStrip: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var regions = [(rect: NSRect, command: () -> Void)]()
    private var drawing = [() -> Void]()
    private let small = NSFont.systemFont(ofSize: 12, weight: .regular)
    private let code = NSFont.systemFont(ofSize: 14, weight: .medium)
    private let word = NSFont.systemFont(ofSize: 17, weight: .regular)
    private let row: CGFloat = 38
    private var hover: Int?
    private var tracker:NSTrackingArea?
    private weak var session:InputSession?
    private var wheel:CGFloat=0
    private var lastWheel:TimeInterval=0
    private var spellingArea:NSRect = .zero
    private var stops=[CGFloat]()
    private var draggingSpelling=false

    /// Display Rime's syllable spaces, but map clicks to the actual ASCII
    /// keys. Already converted prefixes are owned by Rime, not this view.
    private func spelling(_ reading:String,in area:NSRect,session:InputSession) {
        let model=session.model
        let raw=model.roman
        guard !raw.isEmpty, model.displayedSpelling==raw, area.width>1 else {
            label(reading,code,.secondaryLabelColor,area,tail:true)
            return
        }
        let shown=reading.filter{$0 != " "}==raw ? reading:raw
        let text=NSAttributedString(string:shown,attributes:[.font:code,.foregroundColor:NSColor.secondaryLabelColor])
        let line=CTLineCreateWithAttributedString(text)
        var xs:[CGFloat]=[0]
        for (i,ch) in shown.enumerated() where ch != " " {
            xs.append(CTLineGetOffsetForStringIndex(line,i+1,nil))
        }
        let cursor=min(xs.count-1,max(0,raw.count-model.spellingTail))
        let end=xs.last ?? 0
        let shift=max(0,min(end-area.width+2,xs[cursor]-area.width+14))
        let origin=area.minX-shift
        spellingArea=area
        stops=xs.map{$0+origin}
        let caret=stops[cursor]
        let showCaret=model.spellingTail>0
        let y=floor(area.midY-text.size().height/2)
        drawing.append {
            NSGraphicsContext.saveGraphicsState()
            defer {NSGraphicsContext.restoreGraphicsState()}
            NSBezierPath(rect:area).addClip()
            text.draw(at:NSPoint(x:origin,y:y))
            if showCaret {
                NSColor(Color.jade).setFill()
                NSRect(x:round(caret),y:area.midY-8,width:1.5,height:16).fill()
            }
        }
    }
    func letterBoundary(at point:NSPoint)->Int? {
        guard spellingArea.contains(point), !stops.isEmpty else {return nil}
        return stops.indices.min { abs(stops[$0]-point.x)<abs(stops[$1]-point.x) }
    }

    private func measure(_ value: String, _ font: NSFont) -> CGFloat {
        ceil((value as NSString).size(withAttributes: [.font: font]).width)
    }

    private func label(_ value: String, _ font: NSFont, _ color: NSColor, _ area: NSRect,
                       center: Bool = false, tail: Bool = false) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = tail ? .byTruncatingHead : .byTruncatingTail
        paragraph.alignment = center ? .center : .left
        let attr = NSAttributedString(string: value, attributes: [.font: font,
            .foregroundColor: color, .paragraphStyle: paragraph])
        let height = ceil(attr.size().height)
        let rect = NSRect(x: area.minX, y: floor(area.midY - height / 2),
                          width: area.width, height: height + 1)
        drawing.append { attr.draw(in: rect) }
    }

    private func suggestions(_ items:[String],limit:CGFloat,session:InputSession)->NSSize {
        let inset:CGFloat=6
        let badge=NSRect(x:inset,y:7,width:42,height:row-14)
        drawing.append {
            NSColor(Color.mist).setFill()
            NSBezierPath(roundedRect:badge,xRadius:7,yRadius:7).fill()
        }
        label("Tab",code,NSColor(Color.jade),badge,center:true)
        var x=badge.maxX+3
        var visible=[String]()
        for (i,value) in items.enumerated() {
            let space=limit-x-32
            // A two-character word needs ~54pt and a single glyph ~37pt.
            // Reject insufficient remaining space, never the word's width.
            guard space>=44 else {break}
            let width=min(max(44,measure(value,word)+22),space)
            let rect=NSRect(x:x,y:3,width:width,height:row-6)
            if i==0 {
                regions.append((badge,{[weak session] in session?.takePrediction(value)}))
            }
            visible.append(value)
            label(value,word,i==0 ? NSColor(Color.jade):.labelColor,rect.insetBy(dx:8,dy:0))
            regions.append((rect,{[weak session] in session?.takePrediction(value)}))
            x+=width
        }
        let dismiss=NSRect(x:x,y:3,width:27,height:row-6)
        label("×",word,.secondaryLabelColor,dismiss,center:true)
        regions.append((dismiss,{[weak session] in session?.dismissPrediction(reset:true)}))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("续写，Tab 填入首条，Esc 收起。"+visible.joined(separator:"，"))
        return .init(width:ceil(min(limit,dismiss.maxX+4)),height:row)
    }

    func configure(_ session: InputSession, limit: CGFloat) -> NSSize {
        self.session=session
        hover=nil
        spellingArea = .zero
        stops.removeAll(keepingCapacity:true)
        regions.removeAll(keepingCapacity: true)
        drawing.removeAll(keepingCapacity: true)
        if !session.predicted.isEmpty {return suggestions(session.predicted,limit:limit,session:session)}
        let choices = Array(session.candidates)
        let spelling = session.compositionDisplay
        let focus = session.highlight
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        let reading = choices.enumerated().map { n,item in
            "\(n+1) \(item.text)"+(item.correctedSpelling.map{"，纠错拼音 "+$0} ?? "")
        }
        setAccessibilityLabel(([spelling] + reading).joined(separator: "  "))
        let prefix = measure(spelling, code) + 22
        let paged = session.page > 0 || session.hasMore
        let nav: CGFloat = paged ? 48 : 0
        let ideal = choices.map { measure($0.text, word) + ($0.correctedSpelling==nil ? 29:47) }
        let twoLines = prefix > 110 || prefix + ideal.reduce(0,+) + nav + 8 > min(490, limit)
        let rowTop: CGFloat = twoLines ? 23 : 0
        let line = row
        var x: CGFloat = 4
        if !twoLines {
            self.spelling(spelling,in:NSRect(x:11,y:0,width:prefix-17,height:line),session:session)
            x = prefix
            let divider = NSRect(x: x, y: 9, width: 1, height: line - 18)
            drawing.append { NSColor.separatorColor.setFill(); divider.fill() }
            x += 4
        }
        var widths = ideal
        var excess = max(0, widths.reduce(0,+) + x + nav + 5 - limit)
        while excess > 0.5, let i = widths.indices.max(by: { widths[$0] < widths[$1] }), widths[i] > 48 {
            let cut = min(excess, max(1, (widths[i] - 48) / 3))
            widths[i] -= cut
            excess -= cut
        }
        for (i, option) in choices.enumerated() {
            let rect = NSRect(x: x, y: rowTop + 4, width: widths[i], height: line - 8)
            let selected = i == focus
            if selected {
                drawing.append {
                    NSColor(Color.jade).setFill()
                    NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
                }
            }
            label(String(i + 1), small, selected ? NSColor(Color.accentInk) : .secondaryLabelColor,
                  NSRect(x: x + 4, y: rowTop, width: 12, height: line), center: true)
            let repaired=option.correctedSpelling != nil && widths[i]>=57
            let ink=selected ? NSColor(Color.accentInk) : .labelColor
            label(option.text, word, ink,
                  NSRect(x: x + 19, y: rowTop, width: widths[i] - (repaired ? 39:21), height: line))
            if repaired {
                label("↺",code,selected ? ink:NSColor(Color.jade),
                      NSRect(x:rect.maxX-21,y:rowTop,width:18,height:line),center:true)
            }
            regions.append((rect, { [weak session] in session?.pick(option) }))
            x += widths[i]
        }
        if choices.isEmpty {
            let hint = session.model.error ?? "继续输入"
            let width = min(measure(hint, small) + 12, limit - x - 8)
            label(hint, small, .secondaryLabelColor, NSRect(x: x + 4, y: rowTop, width: width, height: line))
            x += width
        }
        if paged {
            for delta in [-1, 1] {
                let enabled = delta < 0 ? session.page > 0 : session.hasMore
                let rect = NSRect(x: x, y: rowTop, width: 24, height: line)
                label(delta < 0 ? "‹" : "›", word, enabled ? .secondaryLabelColor : .disabledControlTextColor,
                      rect, center: true)
                if enabled { regions.append((rect, { [weak session] in session?.move(delta) })) }
                x += rect.width
            }
        }
        let width = ceil(min(limit, max(x + 5, twoLines ? min(prefix, limit) : 0)))
        if twoLines {self.spelling(spelling,in:NSRect(x:10,y:3,width:width-20,height:22),session:session)}
        toolTip=choices.compactMap(\.correctedSpelling).first.map{"↺ 纠错候选 · "+$0}
        window?.invalidateCursorRects(for:self)
        return .init(width: width, height: line + rowTop)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor(Color.panel).setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 0.7
        path.stroke()
        if let hover,regions.indices.contains(hover) {
            NSColor(Color.mist).setFill()
            NSBezierPath(roundedRect:regions[hover].rect.insetBy(dx:0,dy:1),xRadius:7,yRadius:7).fill()
        }
        drawing.forEach { $0() }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracker { removeTrackingArea(tracker) }
        let area=NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],
                                owner:self,userInfo:nil)
        addTrackingArea(area)
        tracker=area
    }
    override func mouseMoved(with event:NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        let index=regions.firstIndex { $0.rect.contains(point) }
        if hover != index {hover=index;needsDisplay=true}
    }
    override func mouseExited(with event:NSEvent) { hover=nil;needsDisplay=true }
    override func scrollWheel(with event:NSEvent) {
        guard event.momentumPhase.isEmpty,let session else {return}
        let y=event.scrollingDeltaY,x=event.scrollingDeltaX
        let delta = abs(x)>abs(y) ? x:y
        if event.timestamp-lastWheel>0.36 || event.phase == .began || wheel*delta<0 {wheel=0}
        wheel+=delta
        lastWheel=event.timestamp
        let threshold:CGFloat=event.hasPreciseScrollingDeltas ? 28:1
        if abs(wheel)>=threshold {
            session.move(wheel<0 ? 1:-1)
            wheel=0
        }
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        draggingSpelling=false
        if let index=letterBoundary(at:point) {
            draggingSpelling=true
            session?.editSpelling(at:index)
            return
        }
        regions.first { $0.rect.contains(point) }?.command()
    }
    override func mouseDragged(with event:NSEvent) {
        guard draggingSpelling,!stops.isEmpty else {return}
        let x=convert(event.locationInWindow,from:nil).x
        let clamped=max(spellingArea.minX,min(spellingArea.maxX-0.25,x))
        if let index=letterBoundary(at:NSPoint(x:clamped,y:spellingArea.midY)) {
            session?.editSpelling(at:index)
        }
    }
    override func mouseUp(with event:NSEvent) {draggingSpelling=false}
    override func resetCursorRects() {
        super.resetCursorRects()
        if !stops.isEmpty {addCursorRect(spellingArea,cursor:.iBeam)}
    }
}

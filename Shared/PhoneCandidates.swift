#if os(iOS)
import SwiftUI
import CoreText

enum PhoneBoard {
    static let side:CGFloat = 3
    static func keysHeight(short:Bool) -> CGFloat { short ? 184:224 }
    static func height(width: CGFloat, short: Bool = false, translation: Bool) -> CGFloat {
        let wide = width > 560
        let base: CGFloat = wide ? 220 : keysHeight(short:short)+94
        return base + (translation ? (wide ? 32 : 44) : 0)
    }
}

/// Rime can return extension ideographs that have no glyph on this phone.
/// Keep Rime indices intact when removing unrenderable alternatives.
enum PhoneGlyphs {
    static func visible(_ text: String) -> Bool {
        guard !text.isEmpty, !text.contains("\u{FFFD}") else { return false }
        if text.unicodeScalars.allSatisfy({ $0.isASCII || (0x4E00...0x9FFF).contains($0.value) }) { return true }
        let attributed = NSAttributedString(string:text,attributes:[.font:UIFont.systemFont(ofSize:20)])
        let line = CTLineCreateWithAttributedString(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else { return false }
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            if let font = attributes[kCTFontAttributeName] {
                let name = CTFontCopyPostScriptName(font as! CTFont) as String
                if name.lowercased().contains("lastresort") { return false }
            }
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating:0,count:count)
            CTRunGetGlyphs(run,CFRange(location:0,length:count),&glyphs)
            if glyphs.contains(0) { return false }
        }
        return true
    }
}

/// The compact strip and expanded rows share the same engine choices.
/// Decorations such as a spelling suggestion never become Rime candidates.
struct PhoneCandidateStrip: View {
    @Bindable var model: Composer
    @Binding var expanded: Bool
    let compact: Bool
    private var spelling: String { model.roman }
    private var next: [String] { model.phoneNextWords }
    private var marks: [String] {
        if model.layout == .latin { return [",","?","!","'","@",":","-","/"] }
        if model.layout == .symbols { return ["+","−","×","÷","=","%","_","#"] }
        return ["？","！","、","…","～","：","@","#"]
    }

    var body: some View {
        HStack(spacing:0) {
            if let message = model.error ?? model.phoneLive?.rephraseNotice {
                Button {
                    model.error = nil
                    model.phoneLive?.clearRephraseNotice()
                } label: {
                    HStack {
                        Text(message).font(.system(size:13)).lineLimit(2)
                        Spacer()
                        Image(systemName:"xmark")
                    }.foregroundStyle(Color.adaptive(0x934113,0xFFBF8C)).padding(.horizontal,10)
                }
                if let live = model.phoneLive, model.canChangeWording(live), live.wordingCount > 1 {
                    WordingPager(model:model,live:live)
                }
            } else if !spelling.isEmpty {
                if model.candidates.isEmpty && model.phoneCorrection == nil {
                    Text("继续输入或修改拼音").font(.subheadline).foregroundStyle(Color.mutedInk)
                        .padding(.horizontal,10)
                    Spacer()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing:1) {
                                Color.clear.frame(width:0,height:1).id("choices-start")
                                let preferred = model.phoneSpaceCorrection != nil
                                if preferred, let hint = model.phoneCorrection { correction(hint,first:true) }
                                if let first = model.candidates.first, first.text != model.phoneCorrection?.word {
                                    cell(first,first:!preferred)
                                }
                                if !preferred, let hint = model.phoneCorrection { correction(hint,first:false) }
                                ForEach(model.candidates.dropFirst(),id:\.self) { option in
                                    if option.text != model.phoneCorrection?.word { cell(option,first:false) }
                                }
                            }
                        }.scrollIndicators(.hidden)
                         .onChange(of:model.reading) { proxy.scrollTo("choices-start",anchor:.leading) }
                    }
                    if model.candidates.count > 3 || model.hasAdditionalCandidates || expanded ||
                        (model.phoneCorrection?.word.count ?? 0) >= 8 || (model.candidates.first?.text.count ?? 0) >= 8 {
                        Divider().padding(.vertical,9)
                        Button {
                            if !expanded && model.candidates.count < 24 { model.loadMoreCandidates() }
                            expanded.toggle()
                        } label: {
                            Image(systemName:expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size:16,weight:.semibold))
                                .frame(width:43).frame(maxHeight:.infinity).contentShape(Rectangle())
                        }.accessibilityLabel(expanded ? "收起候选" : "展开候选")
                            .accessibilityIdentifier("expand-choices")
                    }
                }
            } else if !next.isEmpty {
                Image(systemName:"arrow.turn.down.right").font(.system(size:14,weight:.medium))
                    .foregroundStyle(Color.mutedInk).padding(.leading,8).accessibilityHidden(true)
                ScrollView(.horizontal) {
                    HStack(spacing:0) {
                        ForEach(next,id:\.self) { suffix in
                            Button {
                                model.phoneTouches.finishLetter()
                                model.acceptNextWord(suffix)
                            } label: {
                                Text(suffix).font(.system(size:19)).fixedSize().padding(.horizontal,12)
                                    .frame(minWidth:44).frame(maxHeight:.infinity).contentShape(Rectangle())
                            }.accessibilityIdentifier("next-"+suffix)
                        }
                    }
                }.scrollIndicators(.hidden)
                Button { model.clearPhoneSuggestions() } label: {
                    Image(systemName:"xmark").font(.system(size:14,weight:.medium))
                        .foregroundStyle(Color.mutedInk).frame(width:42).frame(maxHeight:.infinity)
                        .contentShape(Rectangle())
                }.accessibilityLabel("收起联想").accessibilityIdentifier("close-next")
            } else if let live = model.phoneLive, model.canChangeWording(live), live.wordingCount > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing:0) { punctuation(width:44) }
                }.scrollIndicators(.hidden)
                WordingPager(model:model,live:live)
                    .padding(.leading,3)
            } else {
                punctuation(width:nil)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    private func punctuation(width:CGFloat?) -> some View {
        ForEach(marks,id:\.self) { mark in
            Button {
                model.phoneTouches.finishLetter()
                model.phonePunctuation(mark)
            } label: {
                Text(mark).font(.system(size:compact ? 17 : 19,weight:.regular))
                    .frame(width:width).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .contentShape(Rectangle())
            }.accessibilityIdentifier("mark-"+mark)
        }
    }

    private func correction(_ hint:PhoneSpellingHint,first:Bool) -> some View {
        Button {
            model.phoneTouches.finishLetter()
            expanded = false
            model.acceptPhoneCorrection(hint)
        } label: {
            VStack(spacing:0) {
                Text(hint.word).font(.system(size:compact ? 17 : 19,weight:.semibold))
                    .foregroundStyle(first ? Color.accentInk : Color.ink)
                if !compact {
                    HStack(spacing:3) {
                        Image(systemName:"wand.and.stars").font(.system(size:10,weight:.medium))
                        Text(hint.compactSpelling)
                            .font(.system(size:11,weight:.medium))
                    }.foregroundStyle(first ? Color.accentInk.opacity(0.94) : Color.jade)
                }
            }.fixedSize().padding(.horizontal,10).frame(maxHeight:.infinity)
                .background {
                    RoundedRectangle(cornerRadius:10,style:.continuous)
                        .fill(first ? Color.jade : Color.mist).padding(.vertical, compact ? 1:2)
                }.contentShape(Rectangle())
        }.accessibilityLabel("纠错，\(hint.spelling)，\(hint.word)")
         .accessibilityIdentifier("correction-"+hint.word)
    }

    private func cell(_ choice:Candidate,first:Bool) -> some View {
        Button {
            let spelling = model.roman
            model.phoneTouches.finishLetter()
            guard model.roman == spelling else { return }
            expanded = false
            model.selectPhoneCandidate(choice)
        } label: {
            Text(choice.text).font(.system(size:compact ? 18 : 21,weight:first ? .semibold : .regular))
                .fixedSize().padding(.horizontal,11).frame(minWidth:44)
                .frame(maxHeight:.infinity)
                .foregroundStyle(first ? Color.accentInk : Color.ink)
                .background {
                    if first {
                        RoundedRectangle(cornerRadius:10,style:.continuous).fill(Color.jade)
                            .padding(.vertical,compact ? 1 : 3)
                    }
                }.contentShape(Rectangle())
        }.accessibilityIdentifier("candidate-"+choice.text)
        .accessibilityHint(choice.correctedSpelling.map{"另一种拼法，"+$0} ?? "")
        .onAppear {
            if model.hasAdditionalCandidates, choice == model.candidates.last { model.loadMoreCandidates() }
        }
    }
}

struct PhoneChoicePanel: View {
    @Bindable var model: Composer
    @Binding var expanded: Bool
    private struct Row: Identifiable {
        let id: Int
        var items: [Candidate] = []
    }
    private func span(_ item:Candidate, columns:Int) -> Int {
        min(columns, max(1,(item.text.count*20 + 21 + 47)/48))
    }

    private func lines(columns:Int) -> [Row] {
        var rows = [Row(id:0)]
        var used = 0
        for item in model.candidates {
            let size = span(item,columns:columns)
            if used > 0 && used + size > columns {
                rows.append(Row(id:rows.count))
                used = 0
            }
            rows[rows.count-1].items.append(item)
            used += size
        }
        return rows
    }

    var body: some View {
        GeometryReader { g in
            let width = max(1,g.size.width-56)
            let columns = max(1,Int(width/48))
            let unit = width/CGFloat(columns)
            HStack(spacing:6) {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        if let fix = model.phoneCorrection {
                            Button {
                                expanded = false
                                model.acceptPhoneCorrection(fix)
                            } label: {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(fix.word).font(.system(size:19,weight:.medium))
                                    Text("纠错 · " + fix.spelling).font(.system(size:12))
                                        .foregroundStyle(Color.jade)
                                }.multilineTextAlignment(.leading).padding(10)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                    .background(Color.mist).contentShape(Rectangle())
                            }.accessibilityIdentifier("expanded-correction")
                        }
                        ForEach(lines(columns:columns)) { row in
                            HStack(spacing:0) {
                                ForEach(row.items,id:\.self) { item in
                                    Button {
                                        expanded = false
                                        model.selectPhoneCandidate(item)
                                    } label: {
                                        Text(item.text).font(.system(size:20))
                                            .foregroundStyle(item == model.candidates.first ? Color.jade : Color.ink)
                                            .frame(width:unit*CGFloat(span(item,columns:columns))).frame(minHeight:47)
                                            .contentShape(Rectangle())
                                    }.accessibilityIdentifier("expanded-"+item.text)
                                }
                            }
                            Divider().padding(.horizontal,6).accessibilityHidden(true)
                        }
                        if model.hasAdditionalCandidates {
                            Button("更多候选") { model.loadMoreCandidates() }
                                .frame(maxWidth:.infinity,minHeight:44)
                                .foregroundStyle(Color.jade)
                                .accessibilityIdentifier("more-choices")
                        }
                    }
                }.frame(width:width).background(Color.panel,in:.rect(cornerRadius:10))
                    .clipShape(.rect(cornerRadius:10)).id(model.reading)
                VStack(spacing:5) {
                    Button { expanded = false } label: {
                        Image(systemName:"chevron.up").font(.system(size:16,weight:.semibold))
                            .frame(width:48,height:46).background(Color.cap,in:.rect(cornerRadius:8))
                    }.accessibilityLabel("收起候选").accessibilityIdentifier("collapse-choices")
                    Spacer(minLength:0)
                    Button { model.backspace() } label: {
                        Image(systemName:"delete.left").font(.system(size:19))
                            .frame(width:48,height:49).background(Color.function,in:.rect(cornerRadius:8))
                    }.accessibilityLabel("退格")
                }
            }
        }
    }
}

struct PhoneEmojiPanel: View {
    @Bindable var model: Composer
    @Binding var visible: Bool
    private var emojis:[String] {KeyboardLook.current.available}
    var body: some View {
        GeometryReader { g in
            VStack(spacing:4) {
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:44),spacing:2)],spacing:2) {
                        ForEach(emojis,id:\.self) { character in
                            Button { model.pickEmoji(String(character)) } label: {
                                Text(String(character)).font(.system(size:28)).frame(maxWidth:.infinity,minHeight:44)
                                    .contentShape(Rectangle())
                            }.accessibilityIdentifier("emoji-"+String(character))
                        }
                    }
                }
                HStack {
                    Button { visible = false } label: {
                        Image(systemName:"keyboard").frame(width:60,height:40)
                            .background(Color.cap,in:.rect(cornerRadius:8))
                    }.accessibilityLabel("返回键盘")
                    Spacer()
                    Button { model.backspace() } label: {
                        Image(systemName:"delete.left").frame(width:60,height:40)
                            .background(Color.function,in:.rect(cornerRadius:8))
                    }.accessibilityLabel("退格")
                }.padding(.horizontal,3).font(.system(size:19))
            }.frame(height:g.size.height)
        }
    }
}
#endif

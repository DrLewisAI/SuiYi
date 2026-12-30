#if os(iOS)
import SwiftUI

/// An in-keyboard reading surface for long messages. It leaves the host
/// field focused and reuses the current variant without a second request.
struct PhoneTranslationDetail:View {
    let model:Composer
    let live:LiveEnglish
    @Binding var presented:Bool
    var body:some View {
        VStack(spacing:6) {
            HStack {
                Text("核对译文").font(.system(size:15,weight:.semibold))
                Spacer()
                Button {presented=false} label: {
                    Label("收起",systemImage:"arrow.down.right.and.arrow.up.left")
                        .font(.system(size:14,weight:.medium)).foregroundStyle(Color.jade)
                        .frame(minWidth:60,minHeight:37).contentShape(Rectangle())
                }.accessibilityIdentifier("collapse-translation")
            }.padding(.horizontal,10)
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text(model.draft).font(.system(size:16))
                        .foregroundStyle(Color.mutedInk)
                    Divider()
                    Text(live.text).font(.system(size:19,weight:.medium))
                        .lineSpacing(3).foregroundStyle(Color.ink)
                        .accessibilityIdentifier("full-translation")
                    if let notice=live.rephraseNotice ?? model.error {
                        Text(notice).font(.footnote).foregroundStyle(Color.mutedInk)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(13)
            }.id(live.wordingIndex)
                .frame(maxHeight:.infinity)
                .background(Color.panel,in:.rect(cornerRadius:13))
                .clipShape(.rect(cornerRadius:13))
            HStack(spacing:6) {
                if live.wordingCount>1 {WordingPager(model:model,live:live)}
                Button {model.changeWording(live)} label:{
                    Text(live.rephraseTitle).font(.system(size:14,weight:.medium))
                        .foregroundStyle(Color.jade).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(minWidth:74,maxWidth:.infinity,minHeight:44)
                        .background(Color.cap,in:.rect(cornerRadius:10))
                }.disabled(live.rephrasing).accessibilityIdentifier("detail-rewrite")
                Button {model.acceptPhoneLive()} label:{
                    Text(live.retryWording ? "用上版" : live.placed ? "完成":"填入").font(.system(size:15,weight:.semibold))
                        .foregroundStyle(Color.accentInk)
                        .frame(minWidth:68,maxWidth:.infinity,minHeight:44)
                        .background(Color.jade,in:.rect(cornerRadius:10))
                }.disabled(live.rephrasing).accessibilityIdentifier("detail-insert")
            }.frame(height:44)
        }.padding(.horizontal,3)
    }
}
#endif

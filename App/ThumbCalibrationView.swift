import SwiftUI

/// Uses the real key rows at their regular bottom position. The gesture is
/// handled only by the calibration page; it never types into an editor.
struct ThumbCalibrationView:View {
    @Environment(\.dismiss) private var dismiss
    @State private var session=ThumbCalibration()
    @State private var board=Composer()
    @State private var message=""
    @State private var failed=false
    var didChange: () -> Void = {}

    var body:some View {
        GeometryReader { geo in
            let short = geo.size.height < 590
            VStack(spacing:0) {
                HStack {
                    Button("取消") { dismiss() }.frame(minHeight:44)
                    Spacer()
                    Text("手感校准").font(.headline)
                    Spacer()
                    Button("重来") {
                        session=ThumbCalibration()
                        message=""
                    }.frame(minHeight:44).disabled(session.count==0)
                }.padding(.horizontal,20)
                ProgressView(value:Double(session.count),total:Double(ThumbCalibration.keys.count))
                    .tint(.jade).padding(.horizontal,20).accessibilityIdentifier("touch-progress")
                Spacer(minLength:4)
                if let key=session.target {
                    VStack(spacing:short ? 6:14) {
                        Text(key).font(.system(size:short ? 54:86,weight:.medium,design:.rounded))
                            .foregroundStyle(Color.jade)
                            .frame(width:short ? 80:118,height:short ? 80:118)
                            .background(Color.sheetInk,in:.rect(cornerRadius:short ? 22:31))
                            .overlay(RoundedRectangle(cornerRadius:short ? 22:31).stroke(Color.jade.opacity(0.1)))
                            .shadow(color:Color.jade.opacity(0.09),radius:10,y:5)
                            .accessibilityIdentifier("current-letter")
                        Text("按平时的习惯，轻点高亮字母").font(.headline)
                            .fixedSize(horizontal:false,vertical:true)
                        if !short {
                            Text("用你最自然的握姿，无需瞄准中心。")
                                .font(.subheadline).foregroundStyle(Color.mutedInk)
                        }
                    }
                } else if let result = session.result {
                    VStack(spacing:12) {
                        Image(systemName:"checkmark.circle.fill")
                            .font(.system(size:short ? 40:62)).foregroundStyle(Color.jade)
                        Text("校准完成").font(.title2.bold()).accessibilityIdentifier("touch-finished")
                        Text("只微调中文键位边缘的识别，不移动按键。")
                            .font(.subheadline).foregroundStyle(Color.mutedInk)
                        Button {
                            guard PhoneProfileStorage.personal.setTouchOffsets(result) else {
                                failed=true
                                message="没有保存成功，请稍后重试"
                                return
                            }
                            didChange()
                            dismiss()
                        } label:{
                            Text("应用校准").font(.headline).padding(.horizontal,36).frame(height:46)
                                .background(Color.jade,in:Capsule()).foregroundStyle(Color.accentInk)
                        }.accessibilityIdentifier("apply-tuning")
                    }
                }
                Spacer(minLength:0)
                Text(message.isEmpty ? "只在本机保存偏移量，不保存每次点击。" : message)
                    .font(.footnote).foregroundStyle(failed ? Color.red : Color.mutedInk)
                    .frame(minHeight:28).padding(.bottom,short ? 0:8)
                VStack(spacing:0) {
                    HStack {
                        Image(systemName:"hand.tap")
                        Text("轻点字母").fontWeight(.medium)
                        Spacer()
                        Text("\(session.count) / \(ThumbCalibration.keys.count)").monospacedDigit()
                            .accessibilityIdentifier("calibration-count")
                    }.font(.system(size:15,weight:.medium)).padding(.horizontal,16)
                        .frame(height:44)
                    ZStack {
                        KeyRows(model:board,globe:nil,small:false)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        GeometryReader { keys in
                            let w=keys.size.width/10, h=keys.size.height/4
                            if let key = session.target, let pos=PhoneQWERTY.center(key) {
                                Text(key).font(.system(size:25,weight:.semibold,design:.rounded))
                                    .frame(width:w-4,height:h-5)
                                    .background(Color.jade,in:.rect(cornerRadius:9))
                                    .foregroundStyle(Color.accentInk)
                                    .position(x:w*pos.x,y:h*pos.y).accessibilityHidden(true)
                            }
                            Color.clear.contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance:0)
                                    .onEnded { value in
                                        guard session.target != nil,w>0,h>0 else{return}
                                        let p=value.startLocation
                                        failed=false
                                        message=session.sample(point:CGPoint(x:p.x/w,y:p.y/h)) ? "" : "偏得有些远，再试一次"
                                    })
                                .accessibilityElement().accessibilityLabel("校准键盘")
                                .accessibilityIdentifier("calibration-board")
                        }
                    }.frame(height:PhoneBoard.keysHeight(short:short))
                        .padding(.horizontal,PhoneBoard.side).padding(.bottom,3)
                }.background(Color.board.ignoresSafeArea(edges:.bottom))
            }.frame(width:geo.size.width,height:geo.size.height)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.ink)
        }.background(Color.paper.ignoresSafeArea())
            .toolbar(.hidden,for:.navigationBar)
            .tint(.jade)
    }
}

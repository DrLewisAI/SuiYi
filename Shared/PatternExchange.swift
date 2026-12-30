#if os(macOS)
import Foundation
enum PatternExchange {
    static let controls=Notification.Name("org.suiyi.community.settings")
    static func notifyWriter(){
        DistributedNotificationCenter.default().postNotificationName(controls,object:nil,userInfo:nil,deliverImmediately:true)
    }
}
#endif

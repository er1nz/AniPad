// Declaration-only placeholders for unused Gecko C interfaces. Never linked.
import Foundation
public typealias GeckoFetchFlags = [Int]
public enum GeckoCacheMode { case `default` }
public typealias GeckoOrientationLockResult = Int
public typealias xpc_connection_t = NSObject
public protocol SwiftEventDispatcher: AnyObject {}
public protocol GeckoProcessExtension: AnyObject {}
public protocol SwiftGeckoViewRuntime: AnyObject {}
public protocol GeckoEventDispatcher: AnyObject {}
@objc public protocol EventCallback: AnyObject {}
public protocol GeckoViewInteractionDelegate: AnyObject {}
public protocol GeckoViewKeyCommandDelegate: AnyObject {}
public class GeckoViewWindow: NSObject {
 func setInteractionDelegate(_ x: GeckoViewInteractionDelegate?) {}
 func setKeyCommandDelegate(_ x: GeckoViewKeyCommandDelegate?) {}
}

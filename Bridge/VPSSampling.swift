import Foundation

// Only the app and its private XPC service share this interface.
@objc(VPSSampling) protocol VPSSampling {
    func sample(withReply reply: @escaping @Sendable (Bool, String?) -> Void)
}

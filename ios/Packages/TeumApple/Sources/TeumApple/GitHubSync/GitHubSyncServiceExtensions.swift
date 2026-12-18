#if os(iOS) && !EXTENSION
    import AuthenticationServices
    import TeumCore
    import Foundation
    import os.log
    import SwiftUI
    import UIKit

    // MARK: - ASWebAuthenticationPresentationContextProviding

    extension GitHubSyncService: ASWebAuthenticationPresentationContextProviding {
        public func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
            guard let windowScene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first,
                let window = windowScene.windows.first(where: { $0.isKeyWindow })
            else {
                return UIWindow()
            }
            return window
        }
    }
#endif

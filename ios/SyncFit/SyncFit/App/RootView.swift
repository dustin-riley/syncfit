import SwiftUI

struct RootView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if !session.healthAuthorized {
                PermissionView()
            } else if session.deviceToken == nil {
                PairingView()
            } else {
                HomeView()
            }
        }
    }
}

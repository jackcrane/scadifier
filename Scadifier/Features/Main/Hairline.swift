import SwiftUI

/// A rule one screen pixel thick; `Divider` is a whole point.
struct Hairline: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        Color(nsColor: .separatorColor)
            .frame(height: 1 / max(scale, 1))
    }
}

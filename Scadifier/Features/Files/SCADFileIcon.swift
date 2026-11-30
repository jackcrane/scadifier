import SwiftUI

/// The mark of a single .scad file, drawn in the foreground style around it.
struct SCADFileIcon: View {
    let size: CGFloat

    var body: some View {
        Image(.openSCADLogo)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

import SwiftUI

/// The square drawn where the camera was told to focus.
struct FocusMarkerView: View {
    @ScaledMetric private var side = 72.0

    var body: some View {
        Rectangle()
            .stroke(.yellow, lineWidth: 1.5)
            .frame(width: side, height: side)
            .accessibilityLabel("Focus point")
    }
}

#Preview {
    FocusMarkerView()
}

import SwiftUI

/// A `ScrollView` on screen, and the same content laid out plainly when the
/// window is being rendered offscreen.
///
/// **`ImageRenderer` DOES NOT LAY OUT A `ScrollView`'S CONTENTS.** It is not
/// an error and nothing warns: the container draws and everything inside it
/// is simply absent. Six surfaces have been found this way — the margin's
/// script column, the help page, the interactions panel, the contacts tab,
/// the matrix tab and the navigation card — each one published as a picture
/// of GAWP with a hole where its content should be.
///
/// Two files use it, so it lives here rather than beside one of them.
struct ScrollViewOrNot<Content: View>: View {
    @ViewBuilder var content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        if GAWPApp.isRenderingSnapshot {
            // **PINNED TO THE TOP, NOT MERELY UNWRAPPED.**
            //
            // Dropping the `ScrollView` is only half of it. A child taller
            // than its parent CENTRES itself in SwiftUI, so the contacts
            // tab — 29 hydrogen bonds, well past the column's height —
            // came out with its heading and tab bar cut off above the
            // frame and its last rows cut off below. The same thing the
            // help page did, and `.frame(maxHeight:.infinity,
            // alignment:.top)` does NOT fix it: the child has to be given
            // the container's own height before the alignment can bite.
            //
            // Overflow below is then clipped, which is honest — on screen
            // that content is reached by scrolling, and a still picture
            // has no scrolling.
            GeometryReader { geo in
                content()
                    .frame(width: geo.size.width,
                           height: geo.size.height,
                           alignment: .top)
                    .clipped()
            }
        } else {
            ScrollView { content() }
        }
    }
}

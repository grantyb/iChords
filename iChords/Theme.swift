import SwiftUI

/// The handful of colours and fonts that are the app's own. Everything else —
/// backgrounds, labels, separators — comes from the system so that glass surfaces
/// can tint themselves against whatever is behind them, in either appearance.
enum Theme {
    /// Chord symbols, links and the play button.
    static let accent = Color.accentColor
    /// Section headings in the chord sheet.
    static let section = Color("SectionColor")
    /// The favourite heart.
    static let favourite = Color("FavouriteColor")

    static let sheetFontSize: CGFloat = 15
}

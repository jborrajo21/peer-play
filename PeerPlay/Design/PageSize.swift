import SwiftUI

/// How much of the window a game uses, and how large its things are.
///
/// In a window as narrow as a phone, all of it. On an iPad, a column in the middle that leaves
/// space for what stands above and below a board, with larger text, cards and buttons.
struct PageSize: Equatable {
  /// The widest phone has 440.
  static let widestPhone: CGFloat = 500

  /// Nil for the whole window.
  var width: CGFloat?
  /// By how much everything with a fixed size grows.
  var scale: CGFloat = 1
  /// The height of the window when `width` is set.
  private var height: CGFloat = 0

  init() {}

  init(window: CGSize) {
    guard window.width > Self.widestPhone else { return }
    let width = min(window.width, max(360, window.height * 0.7))
    self.width = width
    height = window.height
    scale = min(max(1, width / 400), 2)
  }

  var isLarge: Bool { width != nil }

  /// The width for a board with things of this height above and below it, so that all fits.
  func width(beside others: CGFloat) -> CGFloat? {
    width.map { min($0, max(300, height - others)) }
  }

  /// At least this large, or as large as the player has chosen.
  var textSize: DynamicTypeSize {
    scale >= 1.5 ? .xxxLarge : scale > 1.2 ? .xLarge : .xSmall
  }
}

extension EnvironmentValues {
  @Entry var page = PageSize()
}

extension View {
  /// Tells the pages in this view how large they are. It must fill the window.
  func measuresPage() -> some View { modifier(PageMeasure()) }

  /// Keeps the rows of a list from getting too wide to read on an iPad.
  func readableRows() -> some View { modifier(ReadableRows()) }
}

private struct ReadableRows: ViewModifier {
  @State private var margin: CGFloat?

  func body(content: Content) -> some View {
    content
      .contentMargins(.horizontal, margin, for: .scrollContent)
      .onGeometryChange(for: CGFloat?.self) { proxy in
        let width = proxy.size.width
        return width > 680 ? (width - 640) / 2 : nil
      } action: {
        margin = $0
      }
  }
}

private struct PageMeasure: ViewModifier {
  func body(content: Content) -> some View {
    GeometryReader { proxy in
      let page = PageSize(window: proxy.size)
      content
        .frame(width: proxy.size.width, height: proxy.size.height)
        .environment(\.page, page)
        .transformEnvironment(\.dynamicTypeSize) { $0 = max($0, page.textSize) }
    }
  }
}

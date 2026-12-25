import Foundation

/// Use the edge underneath a side status bar, or reserve a column on a wide display.
/// All dimensions are relative to the current window, including in Split View.
struct NavigationRailLayout {
    let width: CGFloat
    let centerY: CGFloat
    static let buttonHeight: CGFloat = 56
    static let spacing: CGFloat = 8
    static let inset: CGFloat = 6
    static let height = 3 * buttonHeight + 2 * spacing + 2 * inset

    init?(size: CGSize, trailing: CGFloat, regular: Bool, obstructions: [CGRect]) {
        guard trailing >= 60 || (regular && size.width >= 600) else { return nil }
        width = max(72, trailing)
        let edge = size.width + trailing
        let left = edge - width
        let gap: CGFloat = 12
        var start = gap
        var best: ClosedRange<CGFloat>?
        func considerGap(endingAt end: CGFloat) {
            guard end - start >= Self.height else { return }
            if let best, best.upperBound - best.lowerBound >= end - start { return }
            best = start...end
        }
        for rect in obstructions.filter({ $0.maxX > left && $0.minX < edge })
            .sorted(by: { $0.minY < $1.minY }) {
            considerGap(endingAt: min(size.height, rect.minY) - gap)
            start = max(start, rect.maxY + gap)
        }
        considerGap(endingAt: size.height - gap)
        guard let best else { return nil }
        centerY = min(max(size.height / 2, best.lowerBound + Self.height / 2), best.upperBound - Self.height / 2)
    }
}

/// Positions a floating circular back/close button in the upper-right thumb
/// zone, directly underneath any Duo side status or camera occlusion.
struct RightBackButtonLayout: Equatable, Sendable {
    let topOffset: CGFloat
    let railWidth: CGFloat
    static let diameter: CGFloat = 46

    init?(size: CGSize, trailing: CGFloat, regular: Bool, obstructions: [CGRect], alwaysUseRight: Bool = false) {
        guard alwaysUseRight || trailing >= 60 || (regular && size.width >= 600) || size.width >= 600 else {
            return nil
        }
        railWidth = max(72, trailing)
        let edge = size.width + trailing
        let left = edge - railWidth
        let topOcclusion = obstructions
            .filter { $0.maxX > left && $0.minX < edge && $0.minY < max(size.height * 0.45, 240) }
            .map(\.maxY)
            .max()
        if let occlusionBottom = topOcclusion {
            topOffset = occlusionBottom + 12
        } else {
            topOffset = 12
        }
    }
}

enum CatalogGridLayout {
    static func columnCount(width: CGFloat, density: PeachDensity) -> Int {
        switch density {
        case .big:
            if width >= 520 { return 2 }
            return 1
        case .dense:
            if width >= 760 { return 4 }
            if width >= 520 { return 3 }
            return 2
        }
    }
}

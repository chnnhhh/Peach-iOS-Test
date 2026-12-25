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

/// Positions a floating circular back/close button in full-window coordinates
/// (`GeometryReader` with `.ignoresSafeArea()`), aligned horizontally with the
/// Duo top-right status/signal occlusion and placed cleanly underneath it.
struct RightBackButtonLayout: Equatable, Sendable {
    let centerX: CGFloat
    let centerY: CGFloat
    static let diameter: CGFloat = 46
    static let occlusionGap: CGFloat = 14

    init?(
        windowSize: CGSize,
        trailing: CGFloat,
        topSafeArea: CGFloat,
        regular: Bool,
        obstructions: [CGRect],
        alwaysUseRight: Bool = false
    ) {
        let contentWidth = max(0, windowSize.width - trailing)
        guard alwaysUseRight || trailing >= 60 || (regular && contentWidth >= 600) || windowSize.width >= 600 else {
            return nil
        }
        let stripWidth = max(72, trailing)
        let rightZoneMinX = windowSize.width - stripWidth - 20
        let topRightOcclusions = obstructions.filter {
            $0.width > 0 && $0.height > 0
                && $0.maxX > rightZoneMinX
                && $0.minX < windowSize.width
                && $0.minY < max(windowSize.height * 0.45, 240)
        }
        if let union = topRightOcclusions.reduce(CGRect?.none, { acc, rect in acc?.union(rect) ?? rect }) {
            centerX = min(max(Self.diameter / 2 + 8, union.midX), windowSize.width - Self.diameter / 2 - 8)
            centerY = union.maxY + Self.occlusionGap + Self.diameter / 2
        } else {
            // Fallback when status bar is hidden (e.g. fullscreen player) or no occlusion is reported.
            let rightInset = trailing >= 60 ? trailing / 2 : 36
            centerX = windowSize.width - rightInset
            centerY = max(topSafeArea, 14) + 12 + Self.diameter / 2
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

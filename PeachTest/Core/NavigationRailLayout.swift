import Foundation

/// Use the edge underneath a side status bar, or reserve a column on a wide display.
/// All dimensions are relative to the current window, including in Split View.
struct NavigationRailLayout {
    let width: CGFloat
    let centerY: CGFloat
    static let itemCount: Int = 4
    static let buttonHeight: CGFloat = 52
    static let spacing: CGFloat = 6
    static let inset: CGFloat = 6
    static let height = CGFloat(itemCount) * buttonHeight + CGFloat(itemCount - 1) * spacing + 2 * inset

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

struct DuoOcclusionRegion: Equatable, Sendable {
    /// Visual bounding box of the system status/signal occlusion (`region.frame`).
    let frame: CGRect
    /// Margin-expanded clearance box (`frame` expanded by `region.margins`).
    let paddedFrame: CGRect

    init(frame: CGRect, paddedFrame: CGRect? = nil) {
        self.frame = frame
        self.paddedFrame = paddedFrame ?? frame
    }
}

/// Positions a floating circular back/close button in full-window coordinates
/// (`GeometryReader` with `.ignoresSafeArea()`), aligned horizontally with the
/// Duo top-right status/signal occlusion visual center (`region.frame.midX`)
/// and placed cleanly underneath its clearance box (`paddedFrame.maxY`).
struct RightBackButtonLayout: Equatable, Sendable {
    let centerX: CGFloat
    let centerY: CGFloat
    static let diameter: CGFloat = 46
    static let occlusionGap: CGFloat = 14
    /// On iPhone Duo, the top-right status occlusion rect extends flush to the
    /// bezel (`maxX == windowWidth`), while the visible time/signal ring sits
    /// 6pt inward from the rect's center to clear the rounded corner radius.
    static let bezelFlushOpticalInset: CGFloat = 6

    init?(
        windowSize: CGSize,
        trailing: CGFloat,
        topSafeArea: CGFloat,
        regular: Bool,
        obstructions: [DuoOcclusionRegion],
        alwaysUseRight: Bool = false
    ) {
        let contentWidth = max(0, windowSize.width - trailing)
        guard alwaysUseRight || trailing >= 60 || (regular && contentWidth >= 600) || windowSize.width >= 600 else {
            return nil
        }
        let stripWidth = max(72, trailing)
        let rightZoneMinX = windowSize.width - stripWidth - 20
        let topRightOcclusions = obstructions.filter {
            $0.paddedFrame.width > 0 && $0.paddedFrame.height > 0
                && $0.paddedFrame.maxX > rightZoneMinX
                && $0.paddedFrame.minX < windowSize.width
                && $0.paddedFrame.minY < max(windowSize.height * 0.45, 240)
        }
        if let visualUnion = topRightOcclusions.reduce(CGRect?.none, { acc, region in acc?.union(region.frame) ?? region.frame }),
           let clearanceUnion = topRightOcclusions.reduce(CGRect?.none, { acc, region in acc?.union(region.paddedFrame) ?? region.paddedFrame }) {
            let opticalInset: CGFloat = visualUnion.maxX >= windowSize.width - 1 ? Self.bezelFlushOpticalInset : 0
            centerX = min(max(Self.diameter / 2 + 8, visualUnion.midX - opticalInset), windowSize.width - Self.diameter / 2 - 8)
            centerY = clearanceUnion.maxY + Self.occlusionGap + Self.diameter / 2
        } else {
            // Fallback when status bar is hidden (e.g. fullscreen player) or no occlusion is reported.
            let rightInset = trailing >= 60 ? trailing / 2 + Self.bezelFlushOpticalInset : 48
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

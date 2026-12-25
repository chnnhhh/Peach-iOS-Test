import SwiftUI

extension View {
    /// Liquid Glass surface on iOS 26+ with frosted-glass fallback on earlier versions.
    @ViewBuilder
    func duoGlass<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.tint(.black.opacity(0.24)).interactive(), in: shape)
                    .environment(\.colorScheme, .dark)
            } else {
                self.glassEffect(.regular.tint(.black.opacity(0.24)), in: shape)
                    .environment(\.colorScheme, .dark)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .background(.black.opacity(0.22), in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.28), lineWidth: 0.8).allowsHitTesting(false))
                .environment(\.colorScheme, .dark)
        }
    }

    /// Replaces the top-left back button with an upper-right Liquid Glass circular button
    /// positioned right below any Duo side status/camera occlusion.
    func duoRightBackButton(
        icon: String = "chevron.left",
        label: String = "返回",
        alwaysUseRight: Bool = false,
        action: (() -> Void)? = nil
    ) -> some View {
        modifier(DuoRightBackButtonModifier(icon: icon, label: label, alwaysUseRight: alwaysUseRight, action: action))
    }
}

func duoOcclusionRects(in geometry: GeometryProxy) -> [CGRect] {
    if #available(iOS 27.1, *) {
        return geometry.reservedRegions(kind: .occlusion).map { region in
            let frame = region.frame
            let margins = region.margins
            return CGRect(
                x: frame.minX - margins.leading,
                y: frame.minY - margins.top,
                width: frame.width + margins.leading + margins.trailing,
                height: frame.height + margins.top + margins.bottom
            )
        }
    }
    return []
}

struct DuoGlassCircleButton: View {
    let icon: String
    let label: String
    var size: CGFloat = RightBackButtonLayout.diameter
    var fontSize: CGFloat = 18
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .duoGlass(Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct DuoRightBackButtonModifier: ViewModifier {
    let icon: String
    let label: String
    let alwaysUseRight: Bool
    let action: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var hidesSystemBack = false

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(alwaysUseRight || hidesSystemBack || horizontalSizeClass == .regular)
            .overlay {
                GeometryReader { geometry in
                    let obstructions = duoOcclusionRects(in: geometry)
                    let layout = RightBackButtonLayout(
                        windowSize: geometry.size,
                        trailing: geometry.safeAreaInsets.trailing,
                        topSafeArea: geometry.safeAreaInsets.top,
                        regular: horizontalSizeClass == .regular && verticalSizeClass == .regular,
                        obstructions: obstructions,
                        alwaysUseRight: alwaysUseRight
                    )
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .allowsHitTesting(false)
                            .onAppear {
                                updateBackVisibility(layout != nil)
                                logLayout(geometry: geometry, obstructions: obstructions, layout: layout)
                            }
                            .onChange(of: layout) { _, next in
                                updateBackVisibility(next != nil)
                                logLayout(geometry: geometry, obstructions: obstructions, layout: next)
                            }
                        if let layout {
                            DuoGlassCircleButton(icon: icon, label: label) {
                                if let action { action() } else { dismiss() }
                            }
                            .position(x: layout.centerX, y: layout.centerY)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
                .ignoresSafeArea()
            }
    }

    private func logLayout(geometry: GeometryProxy, obstructions: [CGRect], layout: RightBackButtonLayout?) {
        let obs = obstructions.map { "(\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width))x\(Int($0.height)))" }.joined(separator: ",")
        let pos = layout.map { "(\(Int($0.centerX)),\(Int($0.centerY)))" } ?? "nil"
        PeachRuntimeLogger.shared.log(
            "DuoRightBack layout label=\(label) win=\(Int(geometry.size.width))x\(Int(geometry.size.height)) insets=t:\(Int(geometry.safeAreaInsets.top)),r:\(Int(geometry.safeAreaInsets.trailing)) obs=[\(obs)] pos=\(pos)",
            level: .debug,
            category: "layout",
            source: "DuoGlassChrome"
        )
    }

    private func updateBackVisibility(_ active: Bool) {
        if hidesSystemBack != active {
            hidesSystemBack = active
        }
    }
}

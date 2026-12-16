import SwiftUI
import UIKit

/// The whole spectrum, 100 to 5,000 nm, in landscape. Pinch zooms the
/// wavelength axis only (heights stay fixed to today's peak), drag pans, and
/// a double tap or Reset zooms back out.
struct SpectrumFullScreen: View {
    let liveSky: SolarSpectrum.Sky?
    let peakSky: SolarSpectrum.Sky?
    let snap: SolarSpectrum.Snapshot
    let peakSnap: SolarSpectrum.Snapshot
    let onClose: () -> Void

    @AppStorage("spectrumAxis") private var scale: ChartAxis.Scale = .stretched
    @State private var window: ClosedRange<Double> = 0...1
    @State private var pinchStart: ClosedRange<Double>?
    @State private var dragStart: ClosedRange<Double>?
    @State private var selection: SpectrumSelection?
    @State private var motion = SpectrumMotion()
    @State private var cache = CurveCache()
    @State private var hintVisible = true
    /// The "pinch to zoom" card shown for a few seconds on opening.
    @State private var pinchToast = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Enough samples that a deep zoom still has a smooth curve.
    private static let samples = 2400
    private var axis: ChartAxis { .wide(scale) }
    /// The narrowest slice you can zoom to. The linear axis needs to go
    /// further, because UVB is under 1% of its width.
    private var minWidth: Double { Self.minWidth(scale) }
    private static func minWidth(_ scale: ChartAxis.Scale) -> Double { scale == .linear ? 0.005 : 0.03 }
    private var zoomed: Bool { window.upperBound - window.lowerBound < 0.999 }

    private static func layout(_ size: CGSize, _ axis: ChartAxis, _ window: ClosedRange<Double>) -> ChartLayout {
        ChartLayout(size: size, axis: axis, window: window, left: 44, right: 18, top: 32, bottomSpace: 48)
    }

    var body: some View {
        let axis = self.axis
        let live = cache.curve(axis, samples: Self.samples, sky: liveSky)
        let peak = cache.curve(axis, samples: Self.samples, sky: peakSky)
        let liveMean = SpectrumText.mean(live), peakMean = SpectrumText.mean(peak)

        ZStack {
            LinearGradient(colors: [Color(red: 0.24, green: 0.22, blue: 0.45), Color(red: 0.12, green: 0.1, blue: 0.27)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 8) {
                topBar(SpectrumText.headline(axis: axis, snap: snap, peakSnap: peakSnap,
                                             liveMean: liveMean, peakMean: peakMean))

                GeometryReader { geo in
                    chart(axis, live, peak, size: geo.size)
                        .contentShape(Rectangle())
                        .gesture(pinch(geo.size))
                        .simultaneousGesture(pan(geo.size))
                        .onTapGesture(count: 2) { resetZoom() }
                        .onTapGesture { location in
                            dismissPinchToast()
                            let hit: SpectrumSelection? = motion.goldLabel?.insetBy(dx: -8, dy: -8).contains(location) == true
                                ? .average : Self.layout(geo.size, axis, window).hit(location)
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selection = hit == nil || selection == hit ? nil : hit
                            }
                        }
                        .overlay {
                            if pinchToast {
                                PinchHint()
                                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if selection != nil {
                                infoPanel(axis, liveMean: liveMean, peakMean: peakMean)
                                    .frame(width: 300)
                                    .frame(maxHeight: geo.size.height - 70, alignment: .top)
                                    .padding(.top, 40)
                                    .padding(.trailing, 24)
                                    .transition(.opacity)
                            }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("Light reaching you, full spectrum")
                        .accessibilityValue(SpectrumText.accessibilitySummary(axis: axis, snap: snap))
                        .accessibilityActions {
                            Button("Zoom in") { zoom(by: 2) }
                            Button("Zoom out") { zoom(by: 0.5) }
                            if zoomed { Button("Reset zoom") { resetZoom() } }
                            ForEach(axis.bands) { band in
                                Button("About \(band.title)") { selection = .band(band) }
                            }
                            Button("About today's peak") { selection = .peak }
                            Button("About the gold line") { selection = .average }
                        }
                }

                Text("Pinch to zoom the wavelengths · drag to pan · double-tap to reset")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.55))
                    .opacity(hintVisible ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .statusBarHidden()
        .onChange(of: scale) { old, new in
            // Keep the same wavelengths in view when the scale changes.
            let from = ChartAxis.wide(old), to = ChartAxis.wide(new)
            let a = to.position(of: from.wavelength(at: window.lowerBound))
            let b = to.position(of: from.wavelength(at: window.upperBound))
            window = Self.clamp(lower: a, width: max(b - a, Self.minWidth(new)))
        }
        .onDisappear { OrientationLock.set(.portrait) }
        .task {
            // Wait for the rotation to settle, show the card, then let it go.
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.spring(duration: 0.4)) { pinchToast = true }
            try? await Task.sleep(for: .seconds(3.2))
            dismissPinchToast()
        }
    }

    // MARK: Pieces

    private func topBar(_ headline: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("LIGHT REACHING YOU")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.6))
                    .tracking(1.2)
                Text(headline)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
            }
            Spacer(minLength: 8)
            if zoomed {
                Button(action: resetZoom) {
                    Label("Reset zoom", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            AxisScaleMenu(scale: $scale)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.16)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    private func chart(_ axis: ChartAxis, _ live: [Double], _ peak: [Double], size: CGSize) -> some View {
        let window = self.window
        return TimelineView(.animation) { timeline in
            Canvas { context, canvasSize in
                let track = motion.advance(.init(axis: axis, samples: Self.samples), curve: live, outline: peak,
                                           now: timeline.date, reduceMotion: reduceMotion)
                SpectrumRenderer(motion: motion, track: track, layout: Self.layout(canvasSize, axis, window),
                                 selection: selection, sunUp: snap.sunUp,
                                 time: timeline.date.timeIntervalSinceReferenceDate,
                                 reduceMotion: reduceMotion)
                    .draw(in: &context, size: canvasSize)
            }
        }
    }

    @ViewBuilder
    private func infoPanel(_ axis: ChartAxis, liveMean: Double, peakMean: Double) -> some View {
        let panel = SpectrumInfoPanel(selection: selection, axis: axis, snap: snap,
                                      liveMean: liveMean, peakMean: peakMean,
                                      background: Color(red: 0.17, green: 0.15, blue: 0.34).opacity(0.95))
        ViewThatFits(in: .vertical) {
            panel
            ScrollView { panel }
        }
    }

    // MARK: Zoom

    private func pinch(_ size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? window
                if pinchStart == nil {
                    pinchStart = start
                    dragStart = nil
                    withAnimation(.easeOut(duration: 0.4)) { hintVisible = false }
                    dismissPinchToast()
                }
                let layout = Self.layout(size, axis, start)
                let startWidth = start.upperBound - start.lowerBound
                // Zoom about the point between the fingers.
                let anchorX = value.startAnchor.x * size.width
                let fraction = min(1, max(0, Double((anchorX - layout.left) / layout.plotWidth)))
                let anchor = start.lowerBound + fraction * startWidth
                let width = min(1, max(minWidth, startWidth / Double(value.magnification)))
                window = Self.clamp(lower: anchor - fraction * width, width: width)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func pan(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard pinchStart == nil, zoomed || dragStart != nil else { return }
                let start = dragStart ?? window
                if dragStart == nil { dragStart = start; dismissPinchToast() }
                let layout = Self.layout(size, axis, start)
                let width = start.upperBound - start.lowerBound
                let shift = -Double(value.translation.width / layout.plotWidth) * width
                window = Self.clamp(lower: start.lowerBound + shift, width: width)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func dismissPinchToast() {
        guard pinchToast else { return }
        withAnimation(.easeOut(duration: 0.35)) { pinchToast = false }
    }

    private func zoom(by factor: Double) {
        let width = window.upperBound - window.lowerBound
        let centre = window.lowerBound + width / 2
        let next = min(1, max(minWidth, width / factor))
        withAnimation(.easeInOut(duration: 0.25)) { window = Self.clamp(lower: centre - next / 2, width: next) }
    }

    private func resetZoom() {
        guard zoomed else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeInOut(duration: 0.3)) { window = 0...1 }
    }

    private static func clamp(lower: Double, width: Double) -> ClosedRange<Double> {
        let w = min(1, max(1e-4, width))
        let lo = min(max(0, lower), 1 - w)
        return lo...(lo + w)
    }
}

// MARK: - Pinch hint

/// A short animated card showing that the chart pinches to zoom.
private struct PinchHint: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            if reduceMotion {
                glyph(spread: true)
            } else {
                PhaseAnimator([false, true]) { spread in
                    glyph(spread: spread)
                } animation: { _ in .easeInOut(duration: 0.85) }
            }
            Text("Pinch to zoom")
                .font(.system(size: 15, weight: .semibold))
            Text("Drag to pan · double-tap to reset")
                .font(.system(size: 11))
                .opacity(0.75)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(red: 0.12, green: 0.1, blue: 0.27).opacity(0.55)))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .environment(\.colorScheme, .dark)
    }

    /// The hand between two arrows that open and close, like fingers spreading.
    private func glyph(spread: Bool) -> some View {
        HStack(spacing: spread ? 16 : 4) {
            Image(systemName: "chevron.left")
            Image(systemName: spread ? "hand.raised.fingers.spread.fill" : "hand.pinch.fill")
                .font(.system(size: 30))
                .contentTransition(.symbolEffect(.replace))
            Image(systemName: "chevron.right")
        }
        .font(.system(size: 14, weight: .bold))
        .frame(width: 130, height: 42)
    }
}

// MARK: - Orientation

/// The app is portrait-only except while the full-screen spectrum is up.
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    static func set(_ newMask: UIInterfaceOrientationMask) {
        mask = newMask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: newMask)) { _ in }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

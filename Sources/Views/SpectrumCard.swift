import SwiftUI
import UIKit

/// The light reaching you right now, from UVB to the near infrared, against
/// today's peak. Tap a band, tag or number to read about it; the expand
/// button opens a landscape view with the far infrared and pinch zoom.
struct SpectrumCard: View {
    let elevation: Double?
    let cloudPercent: Double
    let uvIndex: Double
    /// The sun's highest point today and the clear-sky UV index there. The
    /// spectrum at that moment is drawn as an outline and fixes the scale,
    /// so the live curve shows how much of the day's potential is here now.
    var peakElevation: Double? = nil
    var peakUVIndex: Double = 0
    /// Session vitamin D rate in IU per hour; sets how many sparkles rise.
    var vitaminDRate: Double = 0
    /// When given, sparkles are handed off to fly to the session total
    /// instead of rising inside the card.
    var sparkStream: SparkStream? = nil

    @State private var selection: SpectrumSelection?
    @AppStorage("spectrumUVCloseUp") private var uvCloseUp = false
    @AppStorage("spectrumAxis") private var scale: ChartAxis.Scale = .stretched
    @State private var motion = SpectrumMotion()
    @State private var cache = CurveCache()
    @State private var showFullScreen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let samples = 240
    private var axis: ChartAxis { uvCloseUp ? .closeUp : .card(scale) }

    var body: some View {
        // Rounded so a session's once-a-second redraws don't recompute the
        // spectrum for a hundredth of a degree.
        let liveSky = SolarSpectrum.sky(elevation: elevation.map { ($0 * 10).rounded() / 10 },
                                        cloudPercent: cloudPercent.rounded(),
                                        uvIndex: (uvIndex * 10).rounded() / 10)
        let peakSky = SolarSpectrum.sky(elevation: peakElevation.map { ($0 * 10).rounded() / 10 },
                                        cloudPercent: 0,
                                        uvIndex: (peakUVIndex * 10).rounded() / 10)
        let snap = SolarSpectrum.snapshot(sky: liveSky)
        let peakSnap = SolarSpectrum.snapshot(sky: peakSky)
        let axis = self.axis
        let live = cache.curve(axis, samples: Self.samples, sky: liveSky)
        let peak = cache.curve(axis, samples: Self.samples, sky: peakSky)
        let liveMean = SpectrumText.mean(live), peakMean = SpectrumText.mean(peak)

        VStack(spacing: 10) {
            header(SpectrumText.headline(axis: axis, snap: snap, peakSnap: peakSnap,
                                         liveMean: liveMean, peakMean: peakMean))

            HStack(spacing: 8) {
                viewToggle
                Spacer(minLength: 0)
                AxisScaleMenu(scale: $scale, disabled: uvCloseUp)
            }

            ZStack {
                chart(axis, live, peak, sunUp: snap.sunUp)
                    .id(axis)
                    .transition(.opacity)
            }
            .frame(height: 250)
            .anchorPreference(key: SparkAnchorsKey.self, value: .bounds) { SparkAnchors(source: $0) }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { drag in
                    let dx = drag.translation.width, dy = drag.translation.height
                    guard abs(dx) > 50, abs(dx) > abs(dy) * 1.5 else { return }
                    show(closeUp: dx < 0)
                }
            )
            .onTapGesture { location in
                let hit: SpectrumSelection? = motion.goldLabel?.insetBy(dx: -8, dy: -8).contains(location) == true
                    ? .average : ChartLayout(size: motion.lastSize, axis: axis).hit(location)
                guard let hit else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.easeInOut(duration: 0.2)) {
                    selection = selection == hit ? nil : hit
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Light reaching you")
            .accessibilityValue(SpectrumText.accessibilitySummary(axis: axis, snap: snap))
            .accessibilityActions {
                Button("Open full screen") { openFullScreen() }
                Button(uvCloseUp ? "Show the spectrum" : "Show the UV close-up") { show(closeUp: !uvCloseUp) }
                ForEach(axis.bands) { band in
                    Button("About \(band.title)") { selection = .band(band) }
                }
                Button("About the vitamin D window") { selection = .vitaminD }
                Button("About today's peak") { selection = .peak }
                Button("About the gold line") { selection = .average }
            }

            SpectrumInfoPanel(selection: selection, axis: axis, snap: snap,
                              liveMean: liveMean, peakMean: peakMean)
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.2))
        .cornerRadius(20)
        .fullScreenCover(isPresented: $showFullScreen, onDismiss: { OrientationLock.set(.portrait) }) {
            SpectrumFullScreen(liveSky: liveSky, peakSky: peakSky, snap: snap, peakSnap: peakSnap,
                               onClose: closeFullScreen)
        }
    }

    // MARK: Pieces

    private func header(_ headline: String) -> some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                Text("LIGHT REACHING YOU")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.6))
                    .tracking(1.2)
                Text(headline)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)

            Button(action: openFullScreen) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.16)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .offset(y: -3)
            .accessibilityLabel("Full screen")
            .accessibilityHint("Shows the whole spectrum in landscape, with pinch to zoom")
        }
    }

    private func chart(_ axis: ChartAxis, _ live: [Double], _ peak: [Double], sunUp: Bool) -> some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let track = motion.advance(.init(axis: axis, samples: Self.samples), curve: live, outline: peak,
                                           now: timeline.date, reduceMotion: reduceMotion)
                SpectrumRenderer(motion: motion, track: track, layout: ChartLayout(size: size, axis: axis),
                                 selection: selection, sunUp: sunUp,
                                 time: timeline.date.timeIntervalSinceReferenceDate,
                                 reduceMotion: reduceMotion,
                                 sparksPerSecond: SparkStream.perSecond(iuPerHour: vitaminDRate),
                                 stream: sparkStream)
                    .draw(in: &context, size: size)
            }
        }
    }

    private var viewToggle: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { closeUp in
                let on = uvCloseUp == closeUp
                Button { show(closeUp: closeUp) } label: {
                    Text(closeUp ? "UV close-up" : "Spectrum")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(on ? .white : .white.opacity(0.6))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(on ? 0.25 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.black.opacity(0.15)))
    }

    // MARK: Actions

    private func show(closeUp: Bool) {
        guard closeUp != uvCloseUp else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        let next: ChartAxis = closeUp ? .closeUp : .card(scale)
        withAnimation(.easeInOut(duration: 0.3)) {
            uvCloseUp = closeUp
            if case .band(let band) = selection, !next.bands.contains(band) { selection = nil }
        }
    }

    private func openFullScreen() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        OrientationLock.set(.landscape)
        showFullScreen = true
    }

    private func closeFullScreen() {
        OrientationLock.set(.portrait)
        showFullScreen = false
    }
}

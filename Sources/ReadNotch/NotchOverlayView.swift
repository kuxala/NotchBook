import AppKit
import ReadNotchCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Real macOS Translucent Frosted / Liquid Glass Backdrop

struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

// MARK: - Seamless MacBook Hardware Notch Silhouette (Concave top-outer shoulders + smooth bottom curves)

struct HardwareNotchShape: Shape {
    var shoulderRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulderRadius, bottomRadius) }
        set {
            shoulderRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let s = min(shoulderRadius, rect.width / 6)
        let b = min(bottomRadius, min((rect.width - s * 2) / 2, rect.height - 2))

        var p = Path()
        // Top-left outer flare
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Top edge straight across bezel
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        // Concave top-right shoulder curving down into right side
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - s, y: rect.minY + s),
            control: CGPoint(x: rect.maxX - s, y: rect.minY)
        )
        // Right vertical edge
        p.addLine(to: CGPoint(x: rect.maxX - s, y: rect.maxY - b))
        // Bottom-right rounded corner
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - s - b, y: rect.maxY),
            control: CGPoint(x: rect.maxX - s, y: rect.maxY)
        )
        // Bottom edge
        p.addLine(to: CGPoint(x: rect.minX + s + b, y: rect.maxY))
        // Bottom-left rounded corner
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + s, y: rect.maxY - b),
            control: CGPoint(x: rect.minX + s, y: rect.maxY)
        )
        // Left vertical edge
        p.addLine(to: CGPoint(x: rect.minX + s, y: rect.minY + s))
        // Concave top-left shoulder back to top-left outer flare
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.minX + s, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - Theme Color Helper

extension NotchThemePreset {
    var accentColor: Color {
        let (r, g, b) = rgb
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Ultra-Minimal Liquid Glass Notch Card

struct NotchOverlayView: View {
    @Bindable var engine: PlaybackEngine
    let onOpenFolderPicker: () -> Void
    let onOpenSettings: () -> Void

    @State private var isDropTargeted = false
    @State private var showOutlinePopover = false
    @State private var hoverExitTask: Task<Void, Never>?

    private let emerald = Color(red: 0.25, green: 0.85, blue: 0.49)
    private let ivory = Color(red: 0.96, green: 0.95, blue: 0.92)

    private var accent: Color { engine.preferences.theme.accentColor }
    private var glassStyle: GlassMaterialStyle { engine.preferences.glassStyle }

    var body: some View {
        Group {
            if engine.isOnPhysicalNotchScreen {
                if engine.isExpanded {
                    macBookExpandedNotch
                        .padding(.horizontal, NotchPanelController.shadowInsetX)
                        .padding(.bottom, NotchPanelController.shadowInsetBottom)
                } else {
                    macBookCollapsedNotchEars
                }
            } else {
                if engine.isExpanded {
                    expandedLiquidGlassCard
                        .padding(.horizontal, NotchPanelController.shadowInsetX)
                        .padding(.top, NotchPanelController.shadowInsetTop)
                        .padding(.bottom, NotchPanelController.shadowInsetBottom)
                } else {
                    collapsedMiniPill
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: engine.isExpanded)
        .animation(.spring(response: 0.22, dampingFraction: 0.86), value: engine.isHovered)
    }

    // MARK: - MacBook Physical Notch: Seamless Collapsed Ears (Zero double-notch!)

    private var macBookCollapsedNotchEars: some View {
        let shape = HardwareNotchShape(
            shoulderRadius: NotchPanelController.notchShoulderWidth,
            bottomRadius: 11
        )
        return HStack(spacing: 0) {
            // Left ear (beside physical camera cutout)
            HStack(spacing: 5) {
                if engine.justBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(emerald)
                } else if let nsImage = engine.coverImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 15, height: 21)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                } else {
                    Image(systemName: engine.isPlaying ? "waveform" : "book.closed.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                }

                if engine.isPlaying && !engine.justBookmarked {
                    Image(systemName: "waveform")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(accent)
                }
            }
            .frame(width: NotchPanelController.notchEarWidth, alignment: .center)

            // Center cutout — sits directly behind the physical MacBook camera notch
            Color.clear
                .frame(width: engine.physicalNotchWidth)

            // Right ear (beside physical camera cutout)
            HStack(spacing: 5) {
                if engine.justBookmarked {
                    Text(engine.bookmarkFeedbackText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(emerald)
                } else {
                    Text(String(format: "%.0f%%", engine.bookProgress.percent))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(ivory.opacity(0.9))
                        .monospacedDigit()

                    if engine.isAgentRunning {
                        Circle()
                            .fill(emerald)
                            .frame(width: 6, height: 6)
                            .shadow(color: emerald.opacity(0.9), radius: 3)
                    } else if engine.isPlaying {
                        Circle()
                            .fill(accent)
                            .frame(width: 5.5, height: 5.5)
                    }
                }
            }
            .frame(width: NotchPanelController.notchEarWidth, alignment: .center)
        }
        .padding(.horizontal, NotchPanelController.notchShoulderWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture {
            engine.setExpanded(true)
        }
        .help("Click either notch ear (or press ⌥⌘B) to expand")
    }

    // MARK: - MacBook Physical Notch: Seamless Expanded Card (Grows directly out of bezel)

    private var macBookExpandedNotch: some View {
        let shape = HardwareNotchShape(
            shoulderRadius: NotchPanelController.notchShoulderWidth,
            bottomRadius: 22
        )
        return VStack(spacing: 0) {
            // Top clearance matching the exact MacBook physical camera notch height
            Color.clear
                .frame(height: max(28, engine.physicalNotchHeight - 4))

            cardInterior
                .padding(.horizontal, NotchPanelController.notchShoulderWidth)
        }
        .background(
            ZStack {
                Color.black
                RadialGradient(
                    colors: [accent.opacity(glassStyle == .ambientGlow ? 0.22 : 0.10), .clear],
                    center: UnitPoint(x: 0.16, y: 0.88),
                    startRadius: 10,
                    endRadius: 230
                )
            }
        )
        .clipShape(shape)
        .overlay(
            shape.stroke(
                LinearGradient(
                    colors: [
                        .clear,
                        Color.white.opacity(0.14),
                        accent.opacity(glassStyle == .ambientGlow ? 0.40 : 0.18),
                        Color.white.opacity(0.14)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.8
            )
        )
        .shadow(color: .black.opacity(0.55), radius: 18, y: 8)
        .contentShape(shape)
        .onHover { hovering in
            handleCardHover(hovering)
        }
    }

    // MARK: - Collapsed Mini Pill (Fits strictly inside the menu bar — zero overlap on tabs)

    private var collapsedMiniPill: some View {
        HStack(spacing: 6) {
            if engine.justBookmarked {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(emerald)
                Text("\(engine.bookmarkFeedbackText) to Markdown")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(emerald)
            } else {
                Image(systemName: engine.isPlaying ? "waveform" : "book.closed.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(accent)

                Text(engine.manifest.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ivory.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(String(format: "%.0f%%", engine.bookProgress.percent))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .fixedSize()

                if engine.isAgentRunning {
                    Circle()
                        .fill(emerald)
                        .frame(width: 5.5, height: 5.5)
                        .shadow(color: emerald.opacity(0.85), radius: 2.5)
                } else if engine.agentJustFinished {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(emerald)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 20)
        .background(liquidGlassBackground(cornerRadius: 10))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.28),
                            accent.opacity(0.28),
                            Color.white.opacity(0.20)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .contentShape(Capsule())
        .onTapGesture {
            engine.setExpanded(true)
        }
        .help("Click to expand NotchBook")
    }

    // MARK: - Expanded Liquid Glass Card (External Monitors — Resting + Hover Reveal)

    private var expandedLiquidGlassCard: some View {
        cardInterior
            .background(liquidGlassBackground(cornerRadius: 24))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(liquidGlassRim(cornerRadius: 24))
            .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
            .shadow(
                color: accent.opacity(glassStyle == .ambientGlow ? 0.24 : 0.08),
                radius: glassStyle == .ambientGlow ? 14 : 6,
                y: 3
            )
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onHover { hovering in
                handleCardHover(hovering)
            }
    }

    private var cardInterior: some View {
        VStack(spacing: 0) {
            // Resting — Reading Mode (Pure calm typography, ZERO clutter)
            HStack(alignment: .center, spacing: 14) {
                coverArtView
                    .frame(width: 56, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 0.6)
                    )
                    .shadow(color: accent.opacity(glassStyle == .ultraClear ? 0.16 : 0.34), radius: 10, y: 3)

                VStack(alignment: .leading, spacing: 7) {
                    // Row 1: Title · 64%       ● Agent · 1m 24s   ⌃
                    HStack(alignment: .center, spacing: 6) {
                        HStack(spacing: 5) {
                            Text(engine.manifest.title)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(ivory)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Text(String(format: "· %.0f%%", engine.bookProgress.percent))
                                .font(.system(size: 14.5, weight: .regular, design: .rounded))
                                .foregroundStyle(ivory.opacity(0.70))
                                .fixedSize()
                        }

                        Spacer(minLength: 8)

                        agentIndicator
                    }

                    // Row 2: Sleek Glowing Progress Bar
                    progressBar

                    // Row 3: 2-line clean SF Pro Read-Along Window
                    rollingReadAlongText
                        .font(.system(size: 13, weight: .regular))
                        .lineSpacing(3)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, engine.isHovered ? 11 : 14)
            .contentShape(Rectangle())
            .onTapGesture {
                engine.setExpanded(false)
            }

            // On Hover — Media Controls Reveal
            if engine.isHovered {
                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 0.75)
                    .padding(.horizontal, 18)

                hoverControlsRow
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Subcomponents

    private var agentIndicator: some View {
        Button {
            engine.toggleManualAgentSession()
        } label: {
            HStack(spacing: 5) {
                if engine.justBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(emerald)
                    Text(engine.bookmarkFeedbackText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(emerald)
                } else if engine.isAgentRunning {
                    Circle()
                        .fill(emerald)
                        .frame(width: 7, height: 7)
                        .shadow(color: emerald.opacity(0.85), radius: 4)
                    Text("\(engine.agentName) · \(engine.agentElapsedText)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ivory.opacity(0.88))
                        .monospacedDigit()
                } else if engine.agentJustFinished {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(emerald)
                    Text("Done")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(emerald)
                } else {
                    Circle()
                        .fill(engine.isPlaying ? accent : Color.white.opacity(0.28))
                        .frame(width: 6.5, height: 6.5)
                    Text(engine.isPlaying ? "Reading" : "Wait Mode")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(ivory.opacity(0.55))
                }
            }
            .fixedSize()
        }
        .buttonStyle(.plain)
        .help("Click to toggle Agent Wait Mode (or trigger via http://127.0.0.1:\(engine.preferences.hookPort)/agent/start)")
    }

    private var progressBar: some View {
        GeometryReader { geo in
            let fraction = min(max(engine.bookProgress.percent / 100.0, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.15))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent, accent.opacity(0.85)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, geo.size.width * fraction))
                    .shadow(color: accent.opacity(0.55), radius: 5, y: 0)
            }
        }
        .frame(height: 5)
    }

    /// Clean 2-line rolling window around the active word so long PDF sentences never clip
    private var rollingReadAlongText: Text {
        let words = engine.currentWords
        guard !words.isEmpty else {
            return Text("Drop an audiobook folder or click ••• to load a book.")
                .foregroundStyle(ivory.opacity(0.5))
        }

        let activeCount = (engine.isPlaying || engine.highlightedWordCount > 0)
            ? engine.highlightedWordCount
            : words.count

        let window = ReadAlong.visibleWordWindow(
            words: words,
            activeWordCount: activeCount,
            maxCharsPerWindow: 108
        )
        let slice = Array(window.slice)

        var combined = Text(window.hasPrefix ? "…" : "")
            .foregroundStyle(ivory.opacity(0.55))

        for (localIdx, span) in slice.enumerated() {
            let isLit = localIdx < window.localLitCount
            let isCurrent = engine.isPlaying && localIdx == max(0, window.localLitCount - 1)
            let spacer = localIdx < slice.count - 1 ? " " : ""
            let color: Color
            if isCurrent {
                color = ivory
            } else if isLit {
                color = ivory.opacity(0.90)
            } else {
                color = ivory.opacity(0.32)
            }
            combined = combined + Text(span.text + spacer).foregroundStyle(color)
        }

        if window.hasSuffix {
            combined = combined + Text("…").foregroundStyle(ivory.opacity(0.30))
        }
        return combined
    }

    // MARK: - Hover Controls Row (Exact match to minimalist design)

    private var hoverControlsRow: some View {
        ZStack {
            // Centered core media controls (matches mockup symmetry)
            HStack(spacing: 16) {
                Button {
                    engine.previousSentence()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ivory.opacity(0.9))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Previous sentence")

                // Signature frosted circular Play/Pause button
                Button {
                    engine.togglePlay()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ivory)
                        .offset(x: engine.isPlaying ? 0 : 1)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(accent.opacity(0.50))
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(0.32), lineWidth: 0.8)
                                )
                        )
                        .shadow(color: accent.opacity(0.45), radius: 8)
                }
                .buttonStyle(.plain)
                .help(engine.isPlaying ? "Pause" : "Play")

                Button {
                    engine.nextSentence()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ivory.opacity(0.9))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Next sentence")

                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 0.75, height: 18)

                // Single clean glass capsule: Mode · Speed/WPM
                HStack(spacing: 0) {
                    Button {
                        engine.cycleReadingMode()
                    } label: {
                        Text(engine.readingMode.label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ivory.opacity(0.92))
                            .padding(.leading, 10)
                            .padding(.trailing, 4)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .help(engine.hasAudio ? "Switch mode (Audio · Silent · Auto)" : "Auto-Read (add ch-*.mp3 files to this folder for Audio)")

                    Text("·")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ivory.opacity(0.45))

                    Button {
                        engine.cycleSpeedOrWPM()
                    } label: {
                        Text(speedSegmentText)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(ivory.opacity(0.88))
                            .padding(.leading, 4)
                            .padding(.trailing, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .help("Cycle speed / WPM")
                }
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.11))
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                        )
                )
            }

            // Quiet secondary actions on the far right (bookmark + outline + menu)
            HStack {
                Spacer()
                HStack(spacing: 4) {
                    Button {
                        engine.bookmarkCurrentPassage()
                    } label: {
                        Image(systemName: engine.justBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(engine.justBookmarked ? emerald : ivory.opacity(0.55))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Save current passage to Markdown (⌥⌘S)")

                    Button {
                        showOutlinePopover.toggle()
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(ivory.opacity(0.55))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Chapters & Sections")
                    .popover(isPresented: $showOutlinePopover, arrowEdge: .bottom) {
                        outlinePopover
                    }

                    Menu {
                        Button("Load Audiobook Folder…", action: onOpenFolderPicker)
                        Menu("Theme Color") {
                            ForEach(NotchThemePreset.allCases) { preset in
                                Button {
                                    engine.preferences.theme = preset
                                    engine.persistState()
                                } label: {
                                    if engine.preferences.theme == preset {
                                        Label(preset.label, systemImage: "checkmark")
                                    } else {
                                        Text(preset.label)
                                    }
                                }
                            }
                        }
                        Menu("Glass Material") {
                            ForEach(GlassMaterialStyle.allCases) { style in
                                Button {
                                    engine.preferences.glassStyle = style
                                    engine.persistState()
                                } label: {
                                    if engine.preferences.glassStyle == style {
                                        Label(style.label, systemImage: "checkmark")
                                    } else {
                                        Text(style.label)
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("Collapse to Mini Pill") {
                            engine.setExpanded(false)
                        }
                        Button("Library & Settings…", action: onOpenSettings)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ivory.opacity(0.55))
                            .frame(width: 24, height: 24)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("More options")
                }
            }
        }
    }

    private var speedSegmentText: String {
        if engine.readingMode == .autoRead {
            return "\(engine.wpm)w"
        }
        if abs(engine.speed.rounded() - engine.speed) < 0.01 {
            return String(format: "%.1fx", engine.speed)
        }
        return String(format: "%.2gx", engine.speed)
    }

    // MARK: - Glass Material & Specular Rim

    @ViewBuilder
    private func liquidGlassBackground(cornerRadius: CGFloat) -> some View {
        let material: NSVisualEffectView.Material = glassStyle == .ultraClear ? .popover : .hudWindow
        let darkOpacity: Double = {
            switch glassStyle {
            case .frosted: return 0.34
            case .ultraClear: return 0.16
            case .ambientGlow: return 0.30
            }
        }()
        let glowOpacity: Double = {
            switch glassStyle {
            case .frosted: return 0.10
            case .ultraClear: return 0.06
            case .ambientGlow: return 0.25
            }
        }()

        ZStack {
            VisualEffectBackdrop(material: material, blendingMode: .behindWindow)
            Color.black.opacity(darkOpacity)

            // Warm ambient glow beneath the cover and along the bottom edge
            RadialGradient(
                colors: [accent.opacity(glowOpacity), .clear],
                center: UnitPoint(x: 0.16, y: 0.85),
                startRadius: 8,
                endRadius: 230
            )
            RadialGradient(
                colors: [accent.opacity(glowOpacity * 0.65), .clear],
                center: UnitPoint(x: 0.88, y: 0.95),
                startRadius: 8,
                endRadius: 190
            )
        }
    }

    private func liquidGlassRim(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .stroke(
                LinearGradient(
                    colors: isDropTargeted
                        ? [accent, accent]
                        : [
                            Color.white.opacity(0.42),
                            accent.opacity(glassStyle == .ambientGlow ? 0.32 : 0.16),
                            Color.white.opacity(0.18),
                            accent.opacity(glassStyle == .ambientGlow ? 0.50 : 0.24),
                            Color.white.opacity(0.36)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isDropTargeted ? 1.8 : 1.0
            )
    }

    // MARK: - Book Cover Art

    @ViewBuilder
    private var coverArtView: some View {
        if let nsImage = engine.coverImage {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        accent.opacity(0.88),
                        accent.opacity(0.32),
                        Color(red: 0.09, green: 0.06, blue: 0.05)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: 4) {
                    Text(String(engine.manifest.title.prefix(1)).uppercased())
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(ivory)
                    Rectangle()
                        .fill(ivory.opacity(0.55))
                        .frame(width: 18, height: 1)
                    Text(shortCoverSubtitle)
                        .font(.system(size: 7.5, weight: .medium))
                        .foregroundStyle(ivory.opacity(0.78))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private var shortCoverSubtitle: String {
        let words = engine.manifest.title.split(separator: " ").prefix(2)
        return words.joined(separator: " ").uppercased()
    }

    // MARK: - Chapters & Sections Outline Popover

    private var outlinePopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(engine.manifest.sections?.isEmpty == false ? "Sections & Chapters" : "Chapters")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text("\(BookProgressCalculator.formatDuration(ms: engine.bookProgress.remainingAtRateMs)) left")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let sections = engine.manifest.sections, !sections.isEmpty {
                        ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                            Button {
                                engine.seekToSentence(section.sentence)
                                showOutlinePopover = false
                            } label: {
                                HStack(spacing: 6) {
                                    Text(section.title)
                                        .font(.system(
                                            size: section.level <= 1 ? 12 : 11,
                                            weight: section.level <= 1 ? .semibold : .regular
                                        ))
                                        .foregroundStyle(section.level <= 1 ? .primary : .secondary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.leading, section.level <= 1 ? 10 : 22)
                                .padding(.trailing, 10)
                                .padding(.vertical, 5)
                                .background(
                                    section.ch == engine.chapterIndex && section.level <= 1
                                        ? Color.accentColor.opacity(0.14)
                                        : .clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        ForEach(engine.manifest.chapters) { chapter in
                            Button {
                                engine.seekToChapter(chapter.index)
                                showOutlinePopover = false
                            } label: {
                                HStack {
                                    Text(chapter.title)
                                        .font(.system(size: 12, weight: chapter.index == engine.chapterIndex ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(BookProgressCalculator.formatDuration(ms: chapter.durationMs))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    chapter.index == engine.chapterIndex ? Color.accentColor.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
            }
            .frame(width: 300, height: 280)
        }
    }

    // MARK: - Hover & Drag-and-Drop

    private func handleCardHover(_ hovering: Bool) {
        if hovering {
            hoverExitTask?.cancel()
            engine.setHovered(true)
        } else {
            guard !showOutlinePopover else { return }
            hoverExitTask?.cancel()
            hoverExitTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 260_000_000)
                guard !Task.isCancelled, !showOutlinePopover else { return }
                engine.setHovered(false)
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        engine.importDroppedURL(url)
                    }
                }
                return true
            }
        }
        return false
    }
}

import SwiftUI
import AppKit

// MARK: - menu-bar pill

let forest = Color(red: 0.122, green: 0.290, blue: 0.200)        // #1F4A33, the pill
let spotifyGreen = Color(red: 0.118, green: 0.843, blue: 0.376)  // #1ED760, only for the bars

/// Width of the previous / play / next strip at the pill's right end (main.swift uses it for clicks).
enum PillControls {
    static let slot: CGFloat = 19
    static var width: CGFloat { slot * 3 }
}

/// How the pill looks; picked in the right-click menu.
enum PillStyle: String, CaseIterable {
    case controls, progress, glow, both
    var title: String {
        switch self {
        case .controls: return "Cover and controls"
        case .progress: return "Progress fill"
        case .glow: return "Album glow"
        case .both: return "Controls and progress"
        }
    }
    /// Styles with previous / play / next in the pill.
    var hasControls: Bool { self == .controls || self == .both }
    /// Display order in the menu.
    static var menuOrder: [PillStyle] { [.controls, .progress, .both, .glow] }
}

struct PillView: View {
    @ObservedObject var p: Player
    private var active: Bool { p.running && !p.track.title.isEmpty }
    private var fraction: Double { p.track.duration > 0 ? min(1, p.position / p.track.duration) : 0 }

    var body: some View {
        PillContent(p: p)
            .frame(maxWidth: .infinity)
            .frame(height: Pill.height)
            .background(background)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var background: some View {
        if !active {
            Capsule(style: .continuous).fill(Color.primary.opacity(0.12))
        } else {
            switch p.style {
            case .controls:
                Capsule(style: .continuous).fill(Glass.on ? Color.primary.opacity(p.panelOpen ? 0.14 : 0) : forest)
            case .progress, .both:
                // the pill fills, left to right, as the song plays
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Glass.on ? Color.primary.opacity(p.panelOpen ? 0.1 : 0.04) : forest)
                        Rectangle().fill(Glass.on ? Color.primary.opacity(0.14) : forestLight)
                            .frame(width: g.size.width * fraction)
                            .animation(.linear(duration: 1), value: fraction)
                    }
                }
                .clipShape(Capsule(style: .continuous))
            case .glow:
                // the cover itself, blurred, with a progress line along the bottom
                ZStack(alignment: .bottomLeading) {
                    Color.black.opacity(Glass.on ? 0 : 0.6)
                    Color.clear.overlay {
                        if let art = p.art {
                            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).blur(radius: 6)
                        }
                    }
                    .clipped()
                    .opacity(Glass.on ? 0.55 : 1)
                    Color.black.opacity(Glass.on ? 0.15 : 0.35)
                    GeometryReader { g in
                        Rectangle().fill(.white.opacity(0.9))
                            .frame(width: g.size.width * fraction, height: 2)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .animation(.linear(duration: 1), value: fraction)
                    }
                }
                .clipShape(Capsule(style: .continuous))
            }
        }
    }
}

/// Text and glyphs in the pill: the bar's own colour in glass mode (like native items), white otherwise.
var ink: Color { Glass.on ? Color.primary : Color.white }

let forestLight = Color(red: 0.20, green: 0.42, blue: 0.30)

struct PillContent: View {
    @ObservedObject var p: Player
    static let maxTitle = 130.0

    private func title(_ weight: Font.Weight = .medium) -> some View {
        Text(p.track.title)
            .id(p.track.id)                                   // new song: old title fades out, new one in
            .transition(.opacity.combined(with: .offset(y: 3)))
            .font(Theme.sans(Pill.text, weight))
            .foregroundStyle(ink.opacity(p.playing ? 0.92 : 0.6))
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: Self.maxTitle, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
    }

    var body: some View {
        let active = p.running && !p.track.title.isEmpty
        HStack(spacing: 7) {
            if active {
                switch p.style {
                case .controls, .both:
                    Cover(image: p.art, size: Pill.glyph, radius: 4)
                    Equalizer(playing: p.playing, height: 9).foregroundStyle(spotifyGreen)
                    title()
                    HStack(spacing: 0) {
                        ForEach(["backward.fill", p.playing ? "pause.fill" : "play.fill", "forward.fill"], id: \.self) { s in
                            Image(systemName: s).font(.system(size: s.hasPrefix("p") ? 10 : 8.5, weight: .bold))
                                .foregroundStyle(ink.opacity(0.85))
                                .frame(width: PillControls.slot, height: Pill.height)
                        }
                    }
                    .padding(.leading, 1)
                case .progress:
                    Cover(image: p.art, size: Pill.glyph, radius: 4)
                    title()
                    Text(p.track.artist)
                        .font(Theme.sans(Pill.text))
                        .foregroundStyle(ink.opacity(0.55))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: 100, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                case .glow:
                    Equalizer(playing: p.playing, height: 9).foregroundStyle(.white)
                    title(.semibold)
                }
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: Pill.glyph)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: p.track.id)
        .animation(.easeInOut(duration: 0.25), value: p.style)
        .padding(.leading, !active ? Pill.inset : (p.style == .glow ? 10 : Pill.inset))
        .padding(.trailing, !active ? Pill.inset : (p.style.hasControls ? 3 : Pill.padding + 1))
        .frame(height: Pill.height)
        .fixedSize()
    }
}

/// Three bars that dance only while music plays; they settle to a flat line on pause.
struct Equalizer: View {
    var playing: Bool
    var height: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<3) { i in
                    let phase = sin(t * (5.1 + Double(i) * 1.7) + Double(i) * 2.1) * 0.5 + 0.5
                    RoundedRectangle(cornerRadius: 0.75)
                        .fill(.foreground)
                        .frame(width: 2, height: playing ? max(2, height * (0.3 + 0.7 * phase)) : 2)
                }
            }
            .frame(height: height, alignment: .bottom)
        }
    }
}

struct Cover: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().interpolation(.high) }
            else { Rectangle().fill(.white.opacity(0.12)).overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5))) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - panel

struct PanelView: View {
    @ObservedObject var p: Player
    var onHover: (Bool) -> Void = { _ in }
    static let width: CGFloat = 320
    /// The record's colour behind the controls; see-through on glass.
    private var wash: Color { Glass.on ? .clear : p.tint }

    var body: some View {
        Group {
            if p.permissionDenied { blocked }
            else if !p.running { closed }
            else if p.track.title.isEmpty { idle }
            else { nowPlaying }
        }
        .frame(width: Self.width)
        .environment(\.colorScheme, Glass.on ? (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light) : .dark)
        .onHover(perform: onHover)
        .id(p.track.id)   // a new song cross-fades instead of morphing text
    }

    // Compact like ClaudeBar's panel: cover and names in one row, then the controls.
    /// The record's colour, brightened: the one accent in the panel (progress + play).
    private var accent: Color { vivid(p.tint) }

    // Cover and names, then one line of time, then the transport, then volume.
    // A single accent taken from the cover marks progress and the main action.
    private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Cover(image: p.art, size: 52, radius: 6)
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.track.title).font(Theme.sans(14, .semibold)).lineLimit(1)
                    // album only when it says something the title doesn't (singles share the name)
                    Text(p.track.album.isEmpty || p.track.album == p.track.title
                         ? p.track.artist : "\(p.track.artist), \(p.track.album)")
                        .font(Theme.sans(12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 16)

            Scrubber(p: p, accent: accent)
                .padding(.bottom, 10)

            HStack(spacing: 0) {
                ModeButton(on: p.shuffle, symbol: "shuffle", help: "Shuffle", accent: accent) { p.toggleShuffle() }
                Spacer()
                IconButton(symbol: "backward.fill", size: 14, help: "Previous") { p.previous() }
                    .padding(.trailing, 14)
                PlayButton(playing: p.playing, accent: accent) { p.playPause() }
                IconButton(symbol: "forward.fill", size: 14, help: "Next") { p.next() }
                    .padding(.leading, 14)
                Spacer()
                ModeButton(on: p.repeating, symbol: "repeat", help: "Repeat", accent: accent) { p.toggleRepeat() }
            }
            .padding(.bottom, 10)

            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(.tertiary)
                    .frame(width: 12)
                Track1(value: Binding(get: { p.volume / 100 }, set: { p.setVolume($0 * 100) }), height: 3, fill: ink.opacity(0.32))
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).foregroundStyle(.tertiary)
                    .frame(width: 14)
            }
        }
        .padding(16)
        .foregroundStyle(ink)
        .background(LinearGradient(colors: [wash, wash.opacity(Glass.on ? 0.25 : 0.55)], startPoint: .top, endPoint: .bottom))
    }

    private var closed: some View {
        Message(title: "Spotify isn't open", detail: "Open it and pick something to play.",
                button: "Open Spotify") { p.openSpotify() }
    }
    private var idle: some View {
        Message(title: "Nothing playing", detail: "Pick something in Spotify and it shows up here.",
                button: "Open Spotify") { p.openSpotify() }
    }
    private var blocked: some View {
        Message(title: "Encore can't control Spotify",
                detail: "Allow it in System Settings → Privacy & Security → Automation, under Encore.",
                button: "Open Settings") { p.openPrivacySettings() }
    }
}

private struct Message: View {
    let title: String, detail: String, button: String
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "music.note").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.bottom, 6)
            Text(title).font(Theme.sans(15, .semibold))
            Text(detail).font(Theme.sans(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).buttonStyle(Pillish()).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
    }
}

// MARK: - controls

/// Elapsed time, the bar, remaining time: one line.
struct Scrubber: View {
    @ObservedObject var p: Player
    var accent: Color
    @State private var drag: Double?
    var body: some View {
        let d = max(p.track.duration, 1)
        let shown = drag ?? p.position / d
        HStack(spacing: 8) {
            Text(timeText(shown * d)).frame(width: 30, alignment: .trailing)
            Track1(value: Binding(get: { shown }, set: { drag = $0 }), height: 4, fill: accent) { v in
                p.seek(to: v * d); drag = nil
            }
            Text("-" + timeText(d - shown * d)).frame(width: 34, alignment: .leading)
        }
        .font(Theme.sans(10.5).monospacedDigit())
        .foregroundStyle(.secondary)
    }
}

/// A thin track that thickens under the pointer, with a knob only while you're on it.
struct Track1: View {
    @Binding var value: Double
    var height: CGFloat
    var fill: Color = ink
    var onCommit: ((Double) -> Void)? = nil
    @State private var hover = false
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let v = min(max(value, 0), 1)
            let h = hover ? height + 2 : height
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.12))
                Capsule().fill(fill).frame(width: max(h, w * v))
                Circle().fill(.white).frame(width: 11, height: 11)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .offset(x: w * v - 5.5)
                    .opacity(hover ? 1 : 0)
                    .scaleEffect(hover ? 1 : 0.4)
            }
            .frame(height: h)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value = min(max($0.location.x / w, 0), 1) }
                .onEnded { onCommit?(min(max($0.location.x / w, 0), 1)) })
            .onHover { hv in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hover = hv } }
        }
        .frame(height: 14)
    }
}

/// Brightens a dark cover colour into something that reads as an accent on glass or dark.
func vivid(_ c: Color) -> Color {
    guard let n = NSColor(c).usingColorSpace(.deviceRGB) else { return c }
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    n.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    // greys stay neutral instead of turning into a muddy colour
    if s < 0.12 { return Color(white: 0.9) }
    return Color(nsColor: NSColor(hue: h, saturation: min(0.75, max(0.45, s)), brightness: 0.88, alpha: 1))
}

struct PlayButton: View {
    var playing: Bool
    var accent: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.black.opacity(0.85))
                .offset(x: playing ? 0 : 1.5)
                .frame(width: 36, height: 36)
                .background(Circle().fill(accent))
        }
        .buttonStyle(Press())
        .help(playing ? "Pause" : "Play")
        .accessibilityLabel(playing ? "Pause" : "Play")
    }
}

struct IconButton: View {
    let symbol: String, size: CGFloat, help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(Press()).help(help).accessibilityLabel(help)
    }
}

/// Shuffle / repeat: dim when off, full white with a dot underneath when on.
struct ModeButton: View {
    let on: Bool, symbol: String, help: String
    var accent: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? accent : ink.opacity(0.4))
                Circle().fill(accent).frame(width: 3, height: 3).opacity(on ? 1 : 0)
            }
            .frame(width: 30, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(Press()).help(help).accessibilityLabel(help)
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct Pillish: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.sans(12, .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(.black)
            .padding(.horizontal, 14).frame(height: 28)
            .background(Capsule().fill(ink.opacity(configuration.isPressed ? 0.8 : 1)))
    }
}

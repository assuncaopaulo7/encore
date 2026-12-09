import AppKit
import SwiftUI

struct Track: Equatable {
    var id = ""
    var title = ""
    var artist = ""
    var album = ""
    var artURL = ""
    var duration: Double = 0     // seconds
}

/// Talks to the Spotify app with AppleScript. Never launches Spotify by itself
/// (every script is guarded by a running check), except through "Open Spotify".
@MainActor
final class Player: ObservableObject {
    @Published var running = false
    @Published var playing = false
    @Published var track = Track()
    @Published var position: Double = 0
    @Published var volume: Double = 50
    @Published var shuffle = false
    @Published var repeating = false
    @Published var art: NSImage?
    @Published var tint = Color(red: 0.33, green: 0.17, blue: 0.15)   // the record's colour
    @Published var permissionDenied = false
    @Published var style = PillStyle(rawValue: UserDefaults.standard.string(forKey: "pillStyle") ?? "") ?? .controls {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "pillStyle"); onUpdate?() }
    }
    @Published var barHeight: CGFloat = NSStatusBar.system.thickness

    var onUpdate: (() -> Void)?
    @Published var panelOpen = false
    private var timer: Timer?
    private var lastPoll = Date.distantPast
    private var artCache: [String: (NSImage, Color)] = [:]
    static let bundleID = "com.spotify.client"

    func start() {
        DistributedNotificationCenter.default().addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"),
                                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Player.bundleID else { return }
                MainActor.assumeIsolated {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.poll() }
                }
            }
        }
        poll()
        // tick: move the scrubber locally every second, ask Spotify every 1 s with the panel open, else every 5 s
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.playing { self.position = min(self.position + 1, self.track.duration) }
                if self.panelOpen || -self.lastPoll.timeIntervalSinceNow >= 5 { self.poll() }
            }
        }
    }

    private var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    func poll() {
        lastPoll = Date()
        guard isRunning else {
            if running { running = false; playing = false; onUpdate?() }
            return
        }
        let sep = "\u{1F}"
        let script = """
        tell application "Spotify"
          set s to (player state as string)
          if s is "stopped" then return s
          set t to current track
          return s & "\(sep)" & (id of t) & "\(sep)" & (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (album of t) & "\(sep)" & (artwork url of t) & "\(sep)" & (duration of t) & "\(sep)" & (player position as string) & "\(sep)" & (sound volume as string) & "\(sep)" & (shuffling as string) & "\(sep)" & (repeating as string)
        end tell
        """
        guard let out = run(script) else { return }
        running = true
        let f = out.components(separatedBy: sep)
        let wasTrack = track.id, wasPlaying = playing
        if f.count >= 11 {
            playing = f[0] == "playing"
            track = Track(id: f[1], title: f[2], artist: f[3], album: f[4], artURL: f[5],
                          duration: (Double(f[6]) ?? 0) / 1000)
            position = Double(f[7].replacingOccurrences(of: ",", with: ".")) ?? 0
            volume = Double(f[8]) ?? volume
            shuffle = f[9] == "true"
            repeating = f[10] == "true"
        } else {
            playing = false; track = Track()
        }
        if track.id != wasTrack { loadArt() }
        if track.id != wasTrack || playing != wasPlaying { onUpdate?() }
    }

    @discardableResult
    private func run(_ source: String) -> String? {
        var err: NSDictionary?
        let r = NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err, (err[NSAppleScript.errorNumber] as? Int) == -1743 {   // not allowed to control Spotify
            permissionDenied = true; onUpdate?()
            return nil
        }
        if err == nil { permissionDenied = false }
        return r?.stringValue
    }

    // MARK: controls

    private func send(_ cmd: String) {
        guard isRunning else { return }
        run("tell application \"Spotify\" to \(cmd)")
        poll()
    }

    func playPause() {
        playing.toggle()             // feels instant; poll() corrects it
        onUpdate?()
        send("playpause")
    }
    func next() { send("next track") }
    func previous() {
        // like the app: restart the song unless we're in its first seconds
        if position > 4 { seek(to: 0) } else { send("previous track") }
    }
    func seek(to s: Double) { position = s; send("set player position to \(Int(s))") }
    func setVolume(_ v: Double) { volume = v; guard isRunning else { return }; run("tell application \"Spotify\" to set sound volume to \(Int(v))") }
    func toggleShuffle() { shuffle.toggle(); send("set shuffling to \(shuffle)") }
    func toggleRepeat() { repeating.toggle(); send("set repeating to \(repeating)") }

    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    // MARK: artwork + colour

    private func loadArt() {
        let urlString = track.artURL
        if let (img, c) = artCache[urlString] { art = img; tint = c; onUpdate?(); return }
        guard let url = URL(string: urlString) else { art = nil; return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let img = NSImage(data: data) else { return }
            let c = Self.tint(of: img)
            artCache[urlString] = (img, c)
            guard track.artURL == urlString else { return }
            withAnimation(.easeInOut(duration: 0.6)) { art = img; tint = c }
            onUpdate?()
        }
    }

    /// The cover's most colourful average, darkened so white text always reads on it.
    static func tint(of img: NSImage) -> Color {
        let n = 12
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return .gray }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        // weight each pixel by its saturation, so a grey border doesn't win over the colourful middle
        var r = 0.0, g = 0.0, b = 0.0, w = 0.0
        for x in 0..<n { for y in 0..<n {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            let wt = 0.15 + Double(c.saturationComponent) * Double(c.brightnessComponent)
            r += Double(c.redComponent) * wt; g += Double(c.greenComponent) * wt; b += Double(c.blueComponent) * wt; w += wt
        } }
        guard w > 0 else { return .gray }
        let avg = NSColor(red: r / w, green: g / w, blue: b / w, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        avg.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return Color(nsColor: NSColor(hue: h, saturation: min(1, s * 1.15), brightness: min(v, 0.42), alpha: 1))
    }
}

func timeText(_ s: Double) -> String {
    let t = max(0, Int(s.rounded()))
    return "\(t / 60):" + String(format: "%02d", t % 60)
}

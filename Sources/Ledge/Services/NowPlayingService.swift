import AppKit

/// Now Playing for Music and Spotify.
///
/// Reading: both apps broadcast distributed notifications on every track/state change, which
/// needs no permission at all. (The private MediaRemote framework that older notch apps used
/// is locked down since macOS 15.4, so this route is the durable one.)
/// Controls: AppleScript. macOS asks once for permission to control that app.
@MainActor
final class NowPlayingService: ObservableObject {
    enum Player: String { case music = "Music", spotify = "Spotify" }

    @Published private(set) var title: String?
    @Published private(set) var artist: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var player: Player?

    var onChange: (() -> Void)?

    init() {
        let center = DistributedNotificationCenter.default()
        let sources: [(String, Player)] = [
            ("com.apple.Music.playerInfo", .music),
            ("com.spotify.client.PlaybackStateChanged", .spotify),
        ]
        for (name, player) in sources {
            center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                let state = info["Player State"] as? String
                let name = info["Name"] as? String
                let artist = info["Artist"] as? String
                MainActor.assumeIsolated { self?.update(player, state: state, title: name, artist: artist) }
            }
        }
    }

    func update(_ p: Player, state: String?, title: String?, artist: String?) {
        // Ignore a paused/stopped event from one app while another one is playing.
        if p != player, isPlaying, state != "Playing" { return }
        player = p
        isPlaying = state == "Playing"
        if state == "Stopped" { self.title = nil; self.artist = nil } else {
            if let title { self.title = title }
            if let artist { self.artist = artist }
        }
        onChange?()
    }

    func playPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    private func send(_ command: String) {
        let app = (player ?? .music).rawValue
        let source = "tell application \"\(app)\" to \(command)"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
        }
    }
}

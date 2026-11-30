import Foundation

@MainActor
final class NotesStore: ObservableObject {
    @Published var text: String {
        didSet { UserDefaults.standard.set(text, forKey: "note") }
    }
    init() { text = UserDefaults.standard.string(forKey: "note") ?? "" }
}

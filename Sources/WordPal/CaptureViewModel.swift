import Foundation
import WordKit

@MainActor
final class CaptureViewModel: ObservableObject {
    enum Phase { case idle, loading, error(String), candidates }
    @Published var input = ""
    @Published var phase: Phase = .idle
    @Published var candidates: [CaptureCandidate] = []
    @Published var selected: Set<String> = []
    @Published var duplicates: Set<String> = []
    func prepare() {}
    func submit() {}
    func confirm() {}
}

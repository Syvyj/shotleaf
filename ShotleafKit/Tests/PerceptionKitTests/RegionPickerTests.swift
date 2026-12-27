import Testing
import Core
@testable import CaptureKit

@Suite("Region picker")
@MainActor
struct RegionPickerTests {
    @Test("A second request while the screens are being frozen is turned away")
    func oneAtATime() async {
        var frozen = 0
        let picker = RegionPicker { // no screens: the first request ends with an error, without an overlay
            frozen += 1
            try await Task.sleep(for: .milliseconds(100))
            return []
        }
        let first = Task { try await picker.pickArea() }
        try? await Task.sleep(for: .milliseconds(20))
        await #expect(throws: AppError.self) { try await picker.pickArea() }
        #expect(frozen == 1)
        _ = await first.result
        _ = try? await picker.pickArea() // and the picker is free again
        #expect(frozen == 2)
    }
}

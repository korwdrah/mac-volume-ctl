import Testing
@testable import AppVolume

@Suite struct VerificationOptionsTests {
    @Test func testParsesPidGainAndStopAfter() {
        let options = VerificationOptions.parse(["AppVolume", "--pid", "29454", "--gain", "0.5", "--stop-after", "10"])

        #expect(options == VerificationOptions(pid: 29454, gain: 0.5, stopAfter: 10))
    }

    @Test func testGainDefaultsToUnityWithoutStop() {
        let options = VerificationOptions.parse(["AppVolume", "--pid", "5"])

        #expect(options == VerificationOptions(pid: 5, gain: 1, stopAfter: nil))
    }

    @Test func testReturnsNilWithoutUsablePid() {
        #expect(VerificationOptions.parse(["AppVolume"]) == nil)
        #expect(VerificationOptions.parse(["AppVolume", "--pid"]) == nil)
        #expect(VerificationOptions.parse(["AppVolume", "--pid", "abc"]) == nil)
        #expect(VerificationOptions.parse(["AppVolume", "--pid", "0"]) == nil)
    }

    @Test func testReturnsNilForOutOfRangeValues() {
        #expect(VerificationOptions.parse(["AppVolume", "--pid", "5", "--gain", "1.5"]) == nil)
        #expect(VerificationOptions.parse(["AppVolume", "--pid", "5", "--gain", "-0.1"]) == nil)
        #expect(VerificationOptions.parse(["AppVolume", "--pid", "5", "--stop-after", "-1"]) == nil)
    }
}

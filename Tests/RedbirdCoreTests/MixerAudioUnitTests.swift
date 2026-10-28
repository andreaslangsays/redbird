import XCTest
import AudioToolbox
import RealtimeSupport
@testable import RedbirdCore

final class MixerAudioUnitTests: XCTestCase {
    private func unit() throws -> RackAudioUnit {
        let au = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        au.sampleURLs = Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) })
        return au
    }
    private func legacyState(_ au: RackAudioUnit) throws -> [String: Any] {
        var document = au.currentSong()
        document.mixerConfiguration = nil
        document.version = max(1, document.pcfConfiguration == nil ? 1 : 4)
        var values = try XCTUnwrap(au.fullState?["auParameters"] as? [String: Float])
        values.removeValue(forKey: String(ParameterID.mixerEnabled.audioUnitAddress))
        for id in ParameterID.mixerMixIDs { values.removeValue(forKey: String(id.audioUnitAddress)) }
        return ["rackSong": try RackDocumentCodec.encode(document), "auParameters": values]
    }
    func testCompleteMixerSetterCoalescesAtomicBatchesAndRejectsInvalidState() throws {
        let au = try unit()
        var first = MixerConfiguration()
        first.channels[0].distortion = 0.2
        XCTAssertTrue(au.setMixerConfiguration(first))
        var latest = first
        latest.channels[3].compressor = 0.7
        XCTAssertTrue(au.setMixerConfiguration(latest))
        XCTAssertEqual(au.currentSong().mixerConfiguration, latest)
        XCTAssertEqual(au.parameterTree?.parameter(withAddress: ParameterID.d9CompMix.audioUnitAddress)?.value, 0.7)
        var revision: UInt64 = 0
        var enabled: UInt32 = 0
        var values = [Float](repeating: -1, count: 12)
        XCTAssertTrue(values.withUnsafeMutableBufferPointer { rt_au_mixer_take(au.renderer.controls, $0.baseAddress!, &enabled, &revision) })
        XCTAssertEqual(enabled, 1)
        XCTAssertEqual(values[0], 0.2)
        XCTAssertEqual(values[11], 0.7)
        XCTAssertFalse(values.withUnsafeMutableBufferPointer { rt_au_mixer_take(au.renderer.controls, $0.baseAddress!, &enabled, &revision) })
        XCTAssertFalse(au.setMixerConfiguration(MixerConfiguration(channels: [])))
        XCTAssertEqual(au.currentSong().mixerConfiguration, latest)
    }
    func testDerivedLegacyValuesCannotOverwriteNewerBatchOrScalarAutomation() throws {
        let controls = try XCTUnwrap(rt_au_controls_create())
        defer { rt_au_controls_destroy(controls) }
        var values = [Float](repeating: 1, count: 12)
        values.withUnsafeBufferPointer { rt_au_mixer_publish(controls, $0.baseAddress!, 0) }
        var revision: UInt64 = 0
        var enabled: UInt32 = 0
        XCTAssertTrue(values.withUnsafeMutableBufferPointer { rt_au_mixer_take(controls, $0.baseAddress!, &enabled, &revision) })
        XCTAssertTrue(rt_au_mixer_derive(controls, 0, 0.3, revision))
        var derived: Float = 0
        XCTAssertTrue(rt_au_mixer_derived(controls, 0, &derived))
        XCTAssertEqual(derived, 0.3)
        rt_au_mixer_automate(controls, 0, false)
        XCTAssertFalse(rt_au_mixer_derived(controls, 0, &derived))
        XCTAssertFalse(rt_au_mixer_derive(controls, 0, 0.2, revision))
        _ = rt_au_mixer_take_automation(controls)
        values.withUnsafeBufferPointer { rt_au_mixer_publish(controls, $0.baseAddress!, 1) }
        XCTAssertFalse(rt_au_mixer_derive(controls, 0, 0.2, revision))
        XCTAssertFalse(rt_au_mixer_derived(controls, 0, &derived))
    }
    func testNewInstanceUsesMixerWhileStableAddressesAndDefaultsRemainCompatible() throws {
        let au = try unit()
        XCTAssertEqual(ParameterID.s1Cutoff.audioUnitAddress, 0x1001)
        XCTAssertEqual(ParameterID.mixerEnabled.audioUnitAddress, 0x7400)
        XCTAssertEqual(ParameterID.d9CompMix.audioUnitAddress, 0x7442)
        XCTAssertEqual(au.parameterValue(.s1DistMix), 1)
        XCTAssertEqual(au.parameterValue(.mixerEnabled), 1)
        XCTAssertNotNil(au.currentSong().mixerConfiguration)
        XCTAssertEqual(au.currentSong().version, 5)
    }
    func testIndependentCompressorRoutesRoundTripWithMixAmountsAndPCFVersion() throws {
        let a = try unit(), b = try unit()
        a.setParameter(.s1DistMix, value: 0.23)
        a.setParameter(.s2PcfMix, value: 0.47)
        a.setParameter(.d9CompMix, value: 0.68)
        a.setParameter(.s1CompOn, value: 1)
        a.setParameter(.s2CompOn, value: 1)
        a.setParameter(.fxMasterCompOn, value: 1)
        a.setParameter(.customPcfBandpass, value: 1)
        let state = try XCTUnwrap(a.fullState)
        let document = try RackDocumentCodec.decodeSong(try XCTUnwrap(state["rackSong"] as? Data))
        XCTAssertEqual(document.version, 5)
        XCTAssertEqual(document.mixerConfiguration?.channels[0].distortion, 0.23)
        b.fullState = state
        XCTAssertNil(b.stateError)
        XCTAssertEqual(b.parameterValue(.s1CompOn), 1)
        XCTAssertEqual(b.parameterValue(.s2CompOn), 1)
        XCTAssertEqual(b.parameterValue(.fxMasterCompOn), 1)
        XCTAssertEqual(b.parameterValue(.s1DistMix), 0.23)
        XCTAssertEqual(b.parameterValue(.s2PcfMix), 0.47)
        XCTAssertEqual(b.parameterValue(.d9CompMix), 0.68)
    }
    func testLegacyStateWithoutExtendedKeysDoesNotActivateMixerAndKeepsExclusiveRoutes() throws {
        let au = try unit()
        au.fullState = try legacyState(au)
        XCTAssertNil(au.stateError)
        XCTAssertEqual(au.parameterValue(.mixerEnabled), 0)
        au.setParameter(.s1CompOn, value: 1)
        au.setParameter(.s2CompOn, value: 1)
        XCTAssertEqual(au.parameterValue(.s1CompOn), 0)
        let stored = try RackDocumentCodec.decodeSong(try XCTUnwrap(au.fullState?["rackSong"] as? Data))
        XCTAssertNil(stored.mixerConfiguration)
    }
    func testHostMixAutomationUpgradesLegacyAmountsFromRoutesAndPreservesIndependentComps() throws {
        let au = try unit()
        au.fullState = try legacyState(au)
        au.setParameter(.s1DistOn, value: 1)
        au.setParameter(.s2PcfOn, value: 1)
        au.setParameter(.d9CompOn, value: 1)
        au.renderer.parameter(address: ParameterID.s1DistMix.audioUnitAddress, value: 0.35)
        XCTAssertEqual(au.parameterValue(.mixerEnabled), 1)
        XCTAssertEqual(au.parameterValue(.s1DistMix), 0.35)
        XCTAssertEqual(au.parameterValue(.s2PcfMix), 1)
        XCTAssertEqual(au.parameterValue(.d9CompMix), 1)
        XCTAssertEqual(au.parameterValue(.d8CompMix), 0)
        au.renderer.parameter(address: ParameterID.s1CompOn.audioUnitAddress, value: 1)
        XCTAssertEqual(au.parameterValue(.d9CompOn), 1)
        XCTAssertEqual(au.parameterValue(.s1CompOn), 1)
    }
    func testDisablingNewModeRestoresDeterministicLegacyExclusivity() throws {
        let au = try unit()
        au.setParameter(.s1CompOn, value: 1)
        au.setParameter(.s2CompOn, value: 1)
        au.setParameter(.fxMasterCompOn, value: 1)
        au.renderer.parameter(address: ParameterID.mixerEnabled.audioUnitAddress, value: 0)
        XCTAssertEqual(au.parameterValue(.mixerEnabled), 0)
        XCTAssertEqual(au.parameterValue(.s1CompOn), 1)
        XCTAssertEqual(au.parameterValue(.s2CompOn), 0)
        XCTAssertEqual(au.parameterValue(.fxMasterCompOn), 0)
    }
}

import XCTest
@testable import RedbirdCore

final class MixerConfigurationTests: XCTestCase {
    private func payload(version:Int=5) throws -> [String:Any] {
        let song=RackSongDocument(title:"Mixer",patterns303One:Array(repeating:.empty(),count:32),patterns303Two:Array(repeating:.empty(),count:32),patterns808:Array(repeating:TR808Pattern(),count:32),patterns909:Array(repeating:TR909Pattern(),count:32),selections:[0,0,0,0],parameters:ParameterID.allCases.compactMap { id in id.nativeParameter.map { StoredParameter(address:UInt32($0.rawValue),value:$0.defaultValue) } })
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(song)) as? [String:Any])
        object["version"]=version
        object["mixerConfiguration"]=["channels":Array(repeating:["distortion":0.25,"pcf":0.5,"compressor":0.75],count:4)]
        return object
    }
    private func decode(_ object:[String:Any]) throws -> RackSongDocument {
        try RackDocumentCodec.decodeSong(JSONSerialization.data(withJSONObject:object))
    }
    func testVersion5MixerRoundtripSupportsIndependentCompressors() throws {
        var object=try payload()
        var parameters=try XCTUnwrap(object["parameters"] as? [[String:Any]])
        for i in parameters.indices where [0x100d,0x200d,0x3021,0x4022,0x5001].contains(parameters[i]["address"] as? Int ?? -1) { parameters[i]["value"]=1 }
        object["parameters"]=parameters
        let decoded=try decode(object)
        let encoded=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(decoded)) as? [String:Any])
        XCTAssertEqual(encoded["mixerConfiguration"] as? NSDictionary,object["mixerConfiguration"] as? NSDictionary)
        XCTAssertEqual(decoded.version,5)
    }
    func testMixerCannotBeSilentlyAcceptedByOldDocumentVersion() throws {
        XCTAssertThrowsError(try decode(payload(version:4)))
    }
    func testMalformedMixesAreRejectedAndLegacyRemainsLoadable() throws {
        var object=try payload()
        object.removeValue(forKey:"mixerConfiguration");object["version"]=1
        XCTAssertNoThrow(try decode(object))
        object=try payload();object["mixerConfiguration"]=["channels":[]]
        XCTAssertThrowsError(try decode(object))
        object=try payload();object["mixerConfiguration"]=["channels":Array(repeating:["distortion":1.1,"pcf":0.5,"compressor":0.5],count:4)]
        XCTAssertThrowsError(try decode(object))
    }
}

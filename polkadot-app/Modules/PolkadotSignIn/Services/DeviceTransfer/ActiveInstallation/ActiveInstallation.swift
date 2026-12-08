import Foundation
import SubstrateSdk

/// The record naming the user's active installation (Device Transfer RFC §8).
struct ActiveInstallation: Equatable, Codable {
    static let installationIdSize = 32

    let installationId: Data
    let deviceModel: String
    let operatingSystem: String
    /// Milliseconds since the Unix epoch. Shown on inactive phones; the record order is the statement expiry.
    let activatedAt: UInt64
}

enum VersionedActiveDevice: Equatable {
    // swiftlint:disable:next identifier_name
    case v1(ActiveInstallation)
}

extension ActiveInstallation: ScaleCodable {
    init(scaleDecoder: any ScaleDecoding) throws {
        installationId = try scaleDecoder.readAndConfirm(count: Self.installationIdSize)
        deviceModel = try String(scaleDecoder: scaleDecoder)
        operatingSystem = try String(scaleDecoder: scaleDecoder)
        activatedAt = try UInt64(scaleDecoder: scaleDecoder)
    }

    func encode(scaleEncoder: any ScaleEncoding) throws {
        guard installationId.count == Self.installationIdSize else {
            throw ScaleCodingError.unexpectedDecodedValue
        }

        scaleEncoder.appendRaw(data: installationId)
        try deviceModel.encode(scaleEncoder: scaleEncoder)
        try operatingSystem.encode(scaleEncoder: scaleEncoder)
        try activatedAt.encode(scaleEncoder: scaleEncoder)
    }
}

extension VersionedActiveDevice: ScaleCodable {
    init(scaleDecoder: any ScaleDecoding) throws {
        let index = try UInt8(scaleDecoder: scaleDecoder)
        switch index {
        case 0:
            self = try .v1(ActiveInstallation(scaleDecoder: scaleDecoder))
        default:
            throw ScaleCodingError.unexpectedDecodedValue
        }
    }

    func encode(scaleEncoder: any ScaleEncoding) throws {
        switch self {
        case let .v1(installation):
            try UInt8(0).encode(scaleEncoder: scaleEncoder)
            try installation.encode(scaleEncoder: scaleEncoder)
        }
    }
}

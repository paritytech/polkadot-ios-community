import Foundation

/// Remote config JSON objects shared with Android. Decoded with `JSONDecoder`, which ignores keys
/// a model does not declare, so a payload extended with new fields keeps working in older apps.
struct FundingConfigPayload: Decodable {
    let onrampUrl: String?
    let offrampUrl: String?
}

struct AccountDataStoreConfigPayload: Decodable {
    let contractAddress: String?
}

struct DotNsConfigPayload: Decodable {
    let resolverContractAddress: String?
    let registryContractAddress: String?
}

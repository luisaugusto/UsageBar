import Foundation
@testable import UsageBarCore

struct StubTransport: HTTPTransport {
    let statusCode: Int
    var headers: [String: String] = [:]
    let data: Data

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
        return (data, response)
    }
}

func fixture(_ name: String, extension ext: String) throws -> Data {
    let url = Bundle.module.url(forResource: name, withExtension: ext)!
    return try Data(contentsOf: url)
}

//
//  CompanionTestSupport.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
@testable import Sentinel

extension RemoteNetworkEntry {

    /// A finished `GET` that answered 200, unless told otherwise.
    static func sample(
        createdAt: Date = Date(),
        method: String = "GET",
        url: String = "https://api.example.com/v1/users",
        requestHeaders: [String: String] = [:],
        requestBody: Data? = nil,
        statusCode: Int? = 200,
        responseHeaders: [String: String] = [:],
        responseBody: Data? = nil,
        errorDescription: String? = nil,
        isMocked: Bool = false,
        isCompleted: Bool = true
    ) -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: createdAt,
            method: method,
            url: url,
            requestHeaders: requestHeaders,
            requestBody: requestBody.map(RemoteNetworkEntry.Body.init(data:)),
            statusCode: isCompleted ? statusCode : nil,
            responseHeaders: responseHeaders,
            responseBody: responseBody.map(RemoteNetworkEntry.Body.init(data:)),
            errorDescription: errorDescription,
            duration: isCompleted ? 0.2 : nil,
            isMocked: isMocked
        )
    }
}

extension RemoteLogMessage {

    /// An `info` message from the `app` label, unless told otherwise.
    static func sample(
        createdAt: Date = Date(),
        level: RemoteLogMessage.Level = RemoteLogMessage.Level.info,
        label: String = "app",
        text: String = "Signed in",
        metadata: [String: String] = [:]
    ) -> RemoteLogMessage {
        RemoteLogMessage(
            createdAt: createdAt,
            level: level,
            label: label,
            text: text,
            metadata: metadata,
            file: "Session.swift",
            function: "signIn()",
            line: 42
        )
    }
}

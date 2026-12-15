//
//  APIMockHeader.swift
//  Sentinel
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// Headers that mark a request or a response as mocked.
package enum APIMockHeader {

    /// Pulse marks a logged request as mocked when its current request carries this header.
    package static let pulseMocked = "X-PulseRequestMocked"
    /// Added to every mocked response, naming the mock that answered.
    package static let mockName = "X-Sentinel-Mock"
}

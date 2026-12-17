//
//  RemoteDeviceInfo+Current.swift
//  SentinelMacConnection
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(iOS)

import Foundation
import SentinelRemote
import UIKit

extension RemoteDeviceInfo {

    static func current(id: String) -> RemoteDeviceInfo {
        let info = Bundle.main.infoDictionary ?? [:]
        let appName = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? "App"
        return RemoteDeviceInfo(
            id: id,
            deviceName: UIDevice.current.name,
            systemVersion: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            appName: appName,
            bundleID: Bundle.main.bundleIdentifier ?? "",
            appVersion: info["CFBundleShortVersionString"] as? String ?? ""
        )
    }
}

#endif

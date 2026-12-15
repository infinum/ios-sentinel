//
//  RemotePairingKeyStore.swift
//  Sentinel
//
//  Created by Nikola Simunko on 13.10.2026..
//

import CryptoKit
import Foundation
import Sentinel

/// Remembers the pairing keys a device or a Mac shares with the other side, by the other side's id.
///
/// A connection reads and writes it on its own queue, so implementations have to be thread-safe.
package protocol RemotePairingKeyStore: AnyObject {

    func key(forPeer id: String) -> SymmetricKey?
    func save(_ key: SymmetricKey, forPeer id: String)
    func removeKey(forPeer id: String)
}

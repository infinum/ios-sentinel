//
//  JSONNode.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// A JSON body as a tree the inspector expands and collapses.
struct JSONNode: Identifiable, Equatable {

    enum Value: Equatable {
        case object([JSONNode])
        case array([JSONNode])
        case string(String)
        case number(String)
        case bool(Bool)
        case null
    }

    /// Larger bodies show as text: a tree of a few megabytes makes the outline crawl.
    static let maximumSize = 512 * 1024

    /// The positions from the root, such as `$.0.1`, so it's unique in the tree even when keys contain dots.
    let id: String
    /// The key in the parent object, or the index in the parent array; `nil` for the root.
    let key: String?
    let value: Value

    var children: [JSONNode]? {
        switch value {
        case .object(let children), .array(let children):
            return children
        case .string, .number, .bool, .null:
            return nil
        }
    }

    var summary: String {
        switch value {
        case .object(let children):
            return "{\(children.count)}"
        case .array(let children):
            return "[\(children.count)]"
        case .string(let text):
            return "\"\(text)\""
        case .number(let text):
            return text
        case .bool(let flag):
            return flag ? "true" : "false"
        case .null:
            return "null"
        }
    }

    /// The tree of a whole, small enough JSON body, or `nil`.
    static func parse(_ body: RemoteNetworkEntry.Body) -> JSONNode? {
        guard !body.isTruncated,
              body.data.count <= maximumSize,
              let object = try? JSONSerialization.jsonObject(with: body.data, options: [.fragmentsAllowed])
        else { return nil }
        return JSONNode(id: "$", key: nil, object: object)
    }
}

// MARK: - Parsing

private extension JSONNode {

    init(id: String, key: String?, object: Any) {
        self.id = id
        self.key = key
        value = Self.value(of: object, id: id)
    }

    static func value(of object: Any, id: String) -> Value {
        switch object {
        case let dictionary as [String: Any]:
            // JSONSerialization doesn't keep the order of the keys, so they're sorted.
            let children = dictionary.keys.sorted().enumerated().map { index, key in
                JSONNode(id: "\(id).\(index)", key: key, object: dictionary[key] as Any)
            }
            return .object(children)
        case let array as [Any]:
            let children = array.enumerated().map { index, element in
                JSONNode(id: "\(id).\(index)", key: String(index), object: element)
            }
            return .array(children)
        case let text as String:
            return .string(text)
        case let number as NSNumber:
            // JSONSerialization gives Booleans as NSNumber too; only their type tells them apart.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.stringValue)
        default:
            return .null
        }
    }
}

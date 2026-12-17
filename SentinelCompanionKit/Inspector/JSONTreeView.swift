//
//  JSONTreeView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import SwiftUI

/// A JSON body as an outline: the root's children at the top level, each expandable.
struct JSONTreeView: View {

    let root: JSONNode

    var body: some View {
        List(topLevelNodes, children: \.children) { node in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let key = node.key {
                    Text(key)
                        .fontWeight(.semibold)
                }
                Text(node.summary)
                    .foregroundColor(node.children == nil ? .primary : .secondary)
                    .lineLimit(3)
            }
            .font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
        }
        .listStyle(.inset)
    }

    /// The root itself for a scalar or an empty `{}` or `[]`, which would otherwise show an empty list.
    private var topLevelNodes: [JSONNode] {
        guard let children = root.children, !children.isEmpty else { return [root] }
        return children
    }
}

#endif

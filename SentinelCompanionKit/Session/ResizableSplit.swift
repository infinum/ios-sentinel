//
//  ResizableSplit.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import AppKit
import SwiftUI

/// Two views side by side with a divider to drag between them. Unlike `HSplitView`, it starts where
/// `fraction` says rather than where AppKit guesses from the views' sizes.
struct ResizableSplit<Leading: View, Trailing: View>: View {

    /// The leading view's share of the width.
    @Binding var fraction: CGFloat
    let minLeadingWidth: CGFloat
    let minTrailingWidth: CGFloat
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    @State private var dragStartFraction: CGFloat?

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                leading
                    .frame(width: leadingWidth(in: geometry.size.width))
                divider(totalWidth: geometry.size.width)
                trailing
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .coordinateSpace(name: Self.coordinateSpace)
    }
}

// MARK: - Helpers

private extension ResizableSplit {

    static var coordinateSpace: String { "ResizableSplit" }

    func leadingWidth(in totalWidth: CGFloat) -> CGFloat {
        let width = totalWidth * fraction
        // Too narrow for both minimums (the mock panel is open in a small window): share the space instead.
        guard totalWidth >= minLeadingWidth + minTrailingWidth else { return width }
        return min(max(width, minLeadingWidth), totalWidth - minTrailingWidth)
    }

    /// Where the divider can be dragged to, so neither side goes below its minimum.
    func fractionRange(in totalWidth: CGFloat) -> ClosedRange<CGFloat> {
        guard totalWidth >= minLeadingWidth + minTrailingWidth else { return 0.2...0.8 }
        return (minLeadingWidth / totalWidth)...(1 - minTrailingWidth / totalWidth)
    }

    func divider(totalWidth: CGFloat) -> some View {
        Rectangle()
            .fill(Color(nsColor: NSColor.separatorColor))
            .frame(width: 1)
            .overlay(
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { isHovering in
                        if isHovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.coordinateSpace))
                            .onChanged { value in
                                guard totalWidth > 0 else { return }
                                let start = dragStartFraction ?? leadingWidth(in: totalWidth) / totalWidth
                                dragStartFraction = start
                                let proposed = start + value.translation.width / totalWidth
                                let range = fractionRange(in: totalWidth)
                                fraction = min(max(proposed, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in
                                dragStartFraction = nil
                            }
                    )
            )
    }
}

#endif

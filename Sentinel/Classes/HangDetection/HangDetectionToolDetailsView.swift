//
//  HangDetectionToolDetailsView.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import SwiftUI

struct HangDetectionToolDetailsView: View {

    let report: HangDetectionTool.Report

    @State private var threads: [HangThread]?
    @State private var shareItems: [Any] = []
    @State private var showShare = false

    var body: some View {
        List {
            Section {
                Text("Details")
                    .font(.title1Bold)

                ForEach(detailItems, id: \.title) {
                    HangDetailsRow(title: $0.title, value: $0.value)
                }
            }

            if let threads {
                ForEach(Array(threads.enumerated()), id: \.offset) { _, thread in
                    Section {
                        Text(thread.title)
                            .font(.title1Bold)

                        ForEach(Array(thread.frames.enumerated()), id: \.offset) {
                            HangFrameView(index: $0.offset, frame: $0.element)
                        }
                    }
                }
            } else {
                Section {
                    Text("The call stack JSON couldn't be read. Share the raw JSON to look at it.")
                }
            }
        }
        .onAppear {
            // Symbolication reads every loaded image, so it happens once rather than on every render
            if threads == nil {
                threads = HangReportFormatter.threads(for: report)
            }
        }
        .toolbar {
            #if os(macOS)
            let placement = ToolbarItemPlacement.navigation
            #else
            let placement = ToolbarItemPlacement.topBarTrailing
            #endif

            ToolbarItemGroup(placement: placement) {
                Menu(
                    content: {
                        Button("Share text report") { share(report.textReport) }
                        Button("Share raw JSON") { share(rawJSON) }
                        Button("Copy text report") { copy(report.textReport) }
                        Button("Copy raw JSON") { copy(rawJSON) }
                    },
                    label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                )
                .accessibilityIdentifier(AccessibilityIdentifier.hangsShareMenu)
            }
        }
        .share(
            showShare: $showShare,
            items: shareItems,
            didFinish: { showShare = false }
        )
    }
}

private extension HangDetectionToolDetailsView {

    var detailItems: [(title: String, value: String)] {
        [
            ("Kind", report.kindTitle),
            ("Date", report.formattedDateWithTimeZone),
            report.formattedDuration.map { ("Duration", $0) },
            ("Build", report.buildVersion),
            ("OS", report.osVersion),
            ("Device", report.deviceType),
            report.terminationReason.map { ("Termination reason", $0) }
        ].compactMap { $0 }
    }

    var rawJSON: String {
        String(decoding: report.callStackTreeJSON, as: UTF8.self)
    }

    func share(_ text: String) {
        shareItems = [text]
        showShare = true
    }

    func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

private struct HangDetailsRow: View {

    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption1Regular)
                .foregroundColor(.secondary)
            Text(value)
                .font(.body1Regular)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}

private struct HangFrameView: View {

    let index: Int
    let frame: HangThread.Frame

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(header)
                .font(.caption1Regular)
                .foregroundColor(.secondary)
            Text(frame.symbol)
                .font(.body1Regular.monospaced())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // No `textSelection` here: on iOS it takes the long press the context menu needs.
        .contextMenu {
            Button("Copy") {
                #if os(macOS)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(frame.symbol, forType: .string)
                #else
                UIPasteboard.general.string = frame.symbol
                #endif
            }
        }
    }

    /// Frame index, image and samples, e.g. "#0 · Example-iOS · 12 samples"
    private var header: String {
        ["#\(index)", frame.binaryName, frame.sampleCount.map { "\($0) samples" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

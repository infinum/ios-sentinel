//
//  HangDetectionToolView.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import SwiftUI

struct HangDetectionToolView: View {

    @State private var reports: [HangDetectionTool.Report] = []
    @State private var selectedItem: HangDetectionTool.Report.ID?

    var body: some View {
        #if os(macOS)
        // This view is already the detail column of the tool list's split view, and a nested
        // NavigationSplitView lays its detail column out past the window edge.
        HSplitView {
            ContentView(reports: $reports, selectedItem: $selectedItem)
                .frame(minWidth: 300)

            Group {
                if let report = reports.first(where: { $0.id == selectedItem }) {
                    HangDetectionToolDetailsView(report: report)
                } else {
                    Color.clear
                }
            }
            .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
        }
        #else
        ContentView(reports: $reports, selectedItem: $selectedItem)
        #endif
    }
}

private struct ContentView: View {

    @Binding var reports: [HangDetectionTool.Report]
    @Binding var selectedItem: HangDetectionTool.Report.ID?

    var body: some View {
        List(selection: listSelection) {
            Section {
                if reports.isEmpty {
                    Text("No hang reports available")
                } else {
                    ForEach(reports) { report in
                        #if os(macOS)
                        // The split view's detail column shows the selected report.
                        HangReportRow(report: report)
                            .tag(report.id)
                        #else
                        NavigationLink(
                            destination: HangDetectionToolDetailsView(report: report)
                                .navigationBarMaterialBackground(),
                            tag: report.id,
                            selection: $selectedItem,
                            label: { HangReportRow(report: report) }
                        )
                        #endif
                    }
                }
            }

            Section {
                Button(
                    role: .destructive,
                    action: {
                        HangReportStore.shared.deleteAll()
                        reports = []
                        selectedItem = nil
                    },
                    label: {
                        Text("Delete all")
                    }
                )
                .disabled(reports.isEmpty)
                .accessibilityIdentifier(AccessibilityIdentifier.hangsDeleteAllButton)
            } footer: {
                Text("MetricKit doesn't deliver reports in the simulator. On a device, a report arrives shortly after the hang ends or on a later launch.")
            }
        }
        .pushedListTopMargin(isPushed: true)
        .onAppear {
            reports = HangReportStore.shared.reports
        }
        .navigationTitle("Hangs Tool")
    }
}

private extension ContentView {

    /// On iOS rows push through `NavigationLink`, so the list itself doesn't track a selection.
    var listSelection: Binding<HangDetectionTool.Report.ID?>? {
        #if os(macOS)
        $selectedItem
        #else
        nil
        #endif
    }
}

private struct HangReportRow: View {

    let report: HangDetectionTool.Report

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text([report.kindTitle, report.formattedDuration].compactMap { $0 }.joined(separator: " · "))
                .font(.body1Bold)
            Text(report.formattedDate)
                .font(.caption1Regular)
                .foregroundColor(.secondary)
            Text(verbatim: "Build \(report.buildVersion)")
                .font(.caption1Regular)
                .foregroundColor(.secondary)
        }
    }
}

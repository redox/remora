import Assistant
import LLM
import Storage
import SwiftUI

/// The message's estimated cost, followed by its model calls and tools in execution order.
struct MessageDetailsView: View {
    let model: ChatModel
    let turn: ChatTurn
    /// Read once when the popover opens (not on every body evaluation).
    @State private var loaded: [ChatPresentation.CallDetail]?

    private var calls: [ChatPresentation.CallDetail] { loaded ?? [] }
    private var tools: [ToolTrace] { turn.tools }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if loaded == nil {
                ProgressView().controlSize(.small)
            } else if calls.isEmpty {
                Text("No model calls recorded.").foregroundStyle(.secondary)
            } else {
                let total = ChatPresentation.totals(calls.map(\.usage))
                let partial = total.someUnpriced || calls.count < turn.llmCallIDs.count
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Total estimated cost")
                        Spacer()
                        Text(total.estCostUSD.map { UsageDashboard.costText($0, lowerBound: partial) } ?? "Unavailable")
                            .monospacedDigit()
                    }
                    .font(.headline)
                    .accessibilityElement(children: .combine)
                    Text("\(total.inputTokens.formatted()) tokens in · \(total.outputTokens.formatted()) out")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if partial && total.estCostUSD != nil {
                        Text("Some call costs are unavailable.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Divider()
            }
            ForEach(Array(calls.enumerated()), id: \.offset) { _, detail in
                let call = detail.usage
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(detail.purpose) · \(call.model)").font(.callout.weight(.medium))
                    Text("\(call.inputTokens.formatted()) in · \(call.outputTokens.formatted()) out · "
                         + "\(ChatPresentation.cost(call.estCostUSD)) · \(call.at.formatted(date: .omitted, time: .standard))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !tools.isEmpty {
                Divider()
                Text("Tools").font(.callout.weight(.medium))
                ForEach(Array(tools.enumerated()), id: \.offset) { _, t in
                    Text("\(t.ok ? "✓" : "✗") \(t.name)").font(.caption.monospaced())
                }
            }
            Text("Costs are estimates at API list prices, not a bill.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(width: 300, alignment: .leading)
        .task(id: turn.id) {
            loaded = nil
            let details = await model.details(for: turn)
            guard !Task.isCancelled else { return }
            loaded = details
        }
        .onAppear { model.detailsAppeared() }
        .onDisappear { model.detailsDisappeared() }
    }
}

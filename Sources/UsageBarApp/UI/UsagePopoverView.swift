import SwiftUI
import UsageBarCore

struct UsagePopoverView: View {
    @Bindable var store: UsageStore
    @Bindable var notifications: LimitNotificationController
    @Bindable var loginItem: LoginItemController
    let onRefresh: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("UsageBar")
                    .font(.headline)
                Spacer()
                if store.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("Refresh now")
            }

            ProviderUsageView(
                provider: .chatGPT,
                color: .blue,
                state: store.states[.chatGPT] ?? ProviderState()
            )
            Divider()
            ProviderUsageView(
                provider: .claude,
                color: .red,
                state: store.states[.claude] ?? ProviderState()
            )

            Divider()
            VStack(spacing: 8) {
                Toggle("Notifications", isOn: Binding(
                    get: { notifications.isEnabled },
                    set: { value in Task { await notifications.setEnabled(value) } }
                ))
                Toggle("Launch at Login", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem.setEnabled($0) }
                ))
                if let message = loginItem.errorMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack {
                Text("Updates every 5 minutes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit", action: onQuit)
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}

private struct ProviderUsageView: View {
    let provider: ProviderID
    let color: Color
    let state: ProviderState

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(provider.displayName).font(.headline)
                if state.isStale {
                    Text("STALE")
                        .font(.caption2.bold())
                        .foregroundStyle(.orange)
                }
                Spacer()
                if let remaining = state.usage?.displayedRemainingFraction {
                    Text("\(Int((remaining * 100).rounded()))% left")
                        .font(.headline.monospacedDigit())
                } else {
                    Text("—")
                        .foregroundStyle(.secondary)
                }
            }

            if let usage = state.usage,
               let remaining = usage.displayedRemainingFraction {
                ProgressView(value: remaining)
                    .tint(color)

                ForEach(usage.sortedWindows) { window in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(window.label)
                                .font(.subheadline)
                            if let resetsAt = window.resetsAt {
                                Text("Resets \(resetsAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Starts when you use Claude")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(Int((window.remainingFraction * 100).rounded()))%")
                                .font(.subheadline.monospacedDigit())
                            if let resetsAt = window.resetsAt {
                                Text(resetsAt, style: .relative)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Ready")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                HStack {
                    Text(creditLabel(usage.creditState))
                    Spacer()
                    Text("Updated \(usage.fetchedAt, style: .relative)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if state.isRefreshing {
                Text("Loading usage…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Usage unavailable")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let error = state.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
    }

    private func creditLabel(_ state: ProviderUsage.CreditState) -> String {
        switch state {
        case .unavailable:
            "Extra usage credits off"
        case .available(let balance):
            balance.map { "Credits available: \(format($0))" } ?? "Extra usage credits available"
        case .active(let balance):
            balance.map { "Using credits · \(format($0)) left" } ?? "Using usage credits"
        case .unknown:
            "Credit state unavailable"
        }
    }

    private func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}

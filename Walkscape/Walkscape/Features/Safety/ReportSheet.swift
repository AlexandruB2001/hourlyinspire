import SwiftUI
import WalkscapeDomain

/// Report a player, team, group or challenge, and optionally block the player.
/// Reports go to the developer, who reviews them within 24 hours.
struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let target: ReportTarget
    @State private var reason: ReportReason?
    @State private var alsoBlock = false
    @State private var isSending = false
    @State private var message: String?
    @State private var sent = false

    private var heading: String {
        switch target.kind {
        case .user: return "Report @\(target.name)"
        case .team: return "Report team"
        case .group: return "Report group"
        case .challenge: return "Report challenge"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if sent { thanks } else { form }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Palette.night.ignoresSafeArea())
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? "Done" : "Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private var form: some View {
        if target.kind != .user {
            Text("“\(target.name)”")
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.cream)
        }
        Text("What's wrong? We review every report within 24 hours and remove content or players that break the rules.")
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.creamDim)
        VStack(spacing: Theme.Spacing.s) {
            ForEach(ReportReason.allCases) { option in
                Button {
                    reason = option
                } label: {
                    HStack {
                        Text(option.title).font(Theme.Typography.body)
                        Spacer()
                        Image(systemName: reason == option ? "largecircle.fill.circle" : "circle")
                    }
                    .foregroundStyle(reason == option ? Theme.Palette.gold : Theme.Palette.cream)
                    .padding(Theme.Spacing.m)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.s).fill(Theme.Palette.forestRaised))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(reason == option ? .isSelected : [])
            }
        }
        if let userID = target.userID, !model.isBlocked(userID) {
            Toggle(isOn: $alsoBlock) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also block @\(target.name)").font(Theme.Typography.body).foregroundStyle(Theme.Palette.cream)
                    Text("They're removed from your friends, can't send you requests, and are hidden everywhere in the app.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.creamDim)
                }
            }
            .tint(Theme.Palette.gold)
        }
        if let message {
            Text(message).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.ember)
        }
        Button(action: send) {
            Text(isSending ? "Sending…" : "Send report").frame(maxWidth: .infinity)
        }
        .buttonStyle(.pixel)
        .disabled(reason == nil || isSending)
    }

    @ViewBuilder private var thanks: some View {
        Image(systemName: "checkmark.shield.fill")
            .font(.system(size: 44))
            .foregroundStyle(Theme.Palette.gold)
            .frame(maxWidth: .infinity)
        Text("Thanks for letting us know")
            .font(Theme.Typography.headline)
            .foregroundStyle(Theme.Palette.cream)
            .frame(maxWidth: .infinity)
        Text(alsoBlock
             ? "Your report was sent and @\(target.name) is blocked. We'll review it within 24 hours."
             : "Your report was sent. We'll review it within 24 hours.")
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.creamDim)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        Button("Done") { dismiss() }
            .buttonStyle(.pixel)
            .frame(maxWidth: .infinity)
    }

    private func send() {
        guard let reason else { return }
        isSending = true
        message = nil
        Task {
            message = await model.report(target, reason: reason)
            if message == nil, alsoBlock, let userID = target.userID {
                await model.block(userID)
            }
            isSending = false
            sent = message == nil
        }
    }
}

/// Press and hold a player's row to report or block them.
private struct PlayerSafetyMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let target: ReportTarget?
    @State private var reporting: ReportTarget?
    @State private var confirmingBlock = false

    func body(content: Content) -> some View {
        if let target {
            content
                .contextMenu {
                    Button("Report…", systemImage: "exclamationmark.bubble") { reporting = target }
                    if let userID = target.userID {
                        Button("Block", systemImage: "hand.raised", role: .destructive) { confirmingBlock = true }
                            .disabled(model.isBlocked(userID))
                    }
                }
                .sheet(item: $reporting) { ReportSheet(target: $0) }
                .confirmationDialog("Block @\(target.name)?", isPresented: $confirmingBlock, titleVisibility: .visible) {
                    Button("Block", role: .destructive) {
                        if let userID = target.userID { Task { await model.block(userID) } }
                    }
                } message: {
                    Text("They're removed from your friends, can't send you requests, and are hidden everywhere in the app.")
                }
        } else {
            content
        }
    }
}

extension View {
    /// Adds Report and Block to a press-and-hold menu. Pass nil for your own row.
    func playerSafetyMenu(_ target: ReportTarget?) -> some View {
        modifier(PlayerSafetyMenu(target: target))
    }
}

/// A small visible "•••" button with Report and Block, for places where
/// press-and-hold isn't obvious.
struct SafetyMenuButton: View {
    @Environment(AppModel.self) private var model
    let target: ReportTarget
    @State private var reporting: ReportTarget?
    @State private var confirmingBlock = false

    var body: some View {
        Menu {
            Button("Report…", systemImage: "exclamationmark.bubble") { reporting = target }
            if let userID = target.userID {
                Button("Block", systemImage: "hand.raised", role: .destructive) { confirmingBlock = true }
                    .disabled(model.isBlocked(userID))
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.bold))
                .foregroundStyle(Theme.Palette.creamDim)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(target.kind == .user ? "Report or block @\(target.name)" : "Report \(target.name)")
        .sheet(item: $reporting) { ReportSheet(target: $0) }
        .confirmationDialog("Block @\(target.name)?", isPresented: $confirmingBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                if let userID = target.userID { Task { await model.block(userID) } }
            }
        } message: {
            Text("They're removed from your friends, can't send you requests, and are hidden everywhere in the app.")
        }
    }
}

/// Help and safety links for the Profile tab.
struct SafetyLinks: View {
    static let terms = URL(string: "https://alexandrub2001.github.io/terms.html")!
    static let privacy = URL(string: "https://alexandrub2001.github.io/privacy.html")!
    static let contact = URL(string: "mailto:walkscapegame@gmail.com")!

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Divider().overlay(Theme.Palette.ink)
            Text("Help & safety")
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.cream)
            Text("Press and hold any player, or tap •••, to report or block them. We review every report within 24 hours.")
            HStack(spacing: Theme.Spacing.l) {
                Link("Terms of Use", destination: Self.terms)
                Link("Privacy", destination: Self.privacy)
                Link("Contact us", destination: Self.contact)
            }
            .foregroundStyle(Theme.Palette.gold)
        }
    }
}

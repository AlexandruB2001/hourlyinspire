import SwiftUI
import WalkscapeDomain

/// The Social tab: friends, your team, your groups, step challenges and the Daily Leaderboard, switched with the dropdown.
struct FriendsView: View {
    typealias Mode = SocialSection

    @Environment(AppModel.self) private var model
    /// Remembered between launches.
    @AppStorage("walkscape.socialMode") private var mode: Mode = .friends
    @State private var showingAddFriend = false
    @State private var pendingRemoval: TrackParticipant?
    @State private var pendingBlock: TrackParticipant?
    @State private var reporting: ReportTarget?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if model.isSignedIn { DailyLeaderboardNotice() }
                    modePicker
                    if mode == .teams {
                        TeamSection()
                    } else if mode == .groups {
                        GroupsSection()
                    } else if mode == .challenges {
                        ChallengesSection()
                    } else if mode == .leaderboard {
                        DailyLeaderboardSection()
                    } else {
                        if model.account == .signedOut { SignInCard() }
                        trackSection
                        FocusCard()
                        if model.account != .signedOut {
                            leaderboardSection
                            MilestoneFeedSection()
                            FriendRequestsSection()
                        }
                        privacyNote
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Palette.night.ignoresSafeArea())
            .navigationTitle(mode.rawValue)
            .toolbarBackground(Theme.Palette.night, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAddFriend = true } label: {
                        Label("Add friend", systemImage: "person.badge.plus")
                    }
                    .tint(Theme.Palette.gold)
                    .disabled(model.account == .signedOut)
                    .opacity(mode == .friends ? 1 : 0)
                }
            }
            .refreshable {
                switch mode {
                case .friends: await model.refreshFriends()
                case .teams: await model.refreshTeam()
                case .groups: await model.refreshGroups()
                case .challenges: await model.refreshChallenges()
                case .leaderboard: await model.refreshDailyLeaderboard()
                }
            }
            .sheet(isPresented: $showingAddFriend) { AddFriendSheet() }
            .sheet(item: $reporting) { ReportSheet(target: $0) }
            .confirmationDialog("Remove \(pendingRemoval?.name ?? "friend")?", isPresented: removalBinding,
                                titleVisibility: .visible, presenting: pendingRemoval) { friend in
                Button("Remove", role: .destructive) { Task { await model.removeFriend(friend.id) } }
            } message: { friend in
                Text("\(friend.name) won't see your daily progress any more.")
            }
            .confirmationDialog("Block \(pendingBlock?.name ?? "user")?", isPresented: blockBinding,
                                titleVisibility: .visible, presenting: pendingBlock) { friend in
                Button("Block", role: .destructive) { Task { await model.blockFriend(friend.id) } }
            } message: { friend in
                Text("\(friend.name) will be removed and can't send you requests.")
            }
        }
    }

    /// Switches between the friend track, your team and your groups.
    private var modePicker: some View {
        Menu {
            Picker("View", selection: $mode) {
                ForEach(Mode.allCases) { option in
                    Text(option == .challenges && model.pendingChallengeRequests > 0
                         ? "\(option.rawValue) (\(model.pendingChallengeRequests))" : option.rawValue)
                        .tag(option)
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                ItemIcon(spriteID: mode.spriteID, pixel: 2)
                Text(mode.rawValue)
                    .font(Theme.Typography.headline)
                Image(systemName: "chevron.down").font(.caption.weight(.heavy))
                if mode != .challenges && model.pendingChallengeRequests > 0 {
                    // Someone is waiting to join one of your challenges.
                    Circle().fill(Theme.Palette.ember).frame(width: 8, height: 8)
                        .accessibilityLabel("Challenge requests waiting")
                }
            }
            // Keep the icon, the whole name and the chevron: the menu label must
            // never be squeezed (it clipped to "Daily Leaderboar").
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Theme.Palette.cream)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.s).fill(Theme.Palette.forestRaised))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.s).strokeBorder(Theme.Palette.ink, lineWidth: 2))
        }
        .accessibilityLabel("Showing \(mode.rawValue). Switch view")
    }

    private var removalBinding: Binding<Bool> {
        Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
    }

    private var blockBinding: Binding<Bool> {
        Binding(get: { pendingBlock != nil }, set: { if !$0 { pendingBlock = nil } })
    }

    private var trackSection: some View {
        let browser = model.trailBrowser
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                dayArrow("chevron.left", label: "Previous day", enabled: browser.canGoBack) {
                    var next = browser
                    next.goBack()
                    Task { await model.showTrailDay(next.selected) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(browser.isToday ? "Today's shared trail" : "\(browser.selected.weekdayName)'s shared trail",
                            color: browser.isToday ? Theme.Palette.creamDim : Theme.Palette.gold)
                    Text(browser.selected.displayDate)
                        .font(Theme.Typography.caption.monospacedDigit())
                        .foregroundStyle(Theme.Palette.creamDim)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if model.isLoadingTrailDay { ProgressView().tint(Theme.Palette.gold) }
                dayArrow("chevron.right", label: "Next day", enabled: browser.canGoForward) {
                    var next = browser
                    next.goForward()
                    Task { await model.showTrailDay(next.isToday ? nil : next.selected) }
                }
            }
            FriendTrackView(style: .full, participants: browser.isToday ? nil : model.trailParticipants)
            if !browser.isToday {
                Button("Back to today") { Task { await model.showTrailDay(nil) } }
                    .buttonStyle(.pixelQuiet)
            }
            if !browser.isToday, let error = model.trailDayError {
                Label(error, systemImage: "wifi.exclamationmark")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.ember)
            } else if let error = model.friendsError {
                Label(error, systemImage: "wifi.exclamationmark")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.ember)
            }
            Text(model.usesSampleFriends
                 ? "Sample friends for this preview build. Drag to explore; tap a walker or an edge badge to jump to them."
                 : "Drag to explore. Tap a walker or an edge badge to jump to them.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.creamDim)
        }
    }

    /// Steps the shared trail and leaderboard a day back or forward.
    private func dayArrow(_ systemImage: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.headline.weight(.heavy))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(PixelButtonStyle(kind: enabled ? .secondary : .quiet))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }

    private var leaderboardSection: some View {
        let browser = model.trailBrowser
        let entries = Leaderboard.rank(model.trailParticipants)
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SectionHeader(title: browser.isToday ? "Today's leaderboard" : "\(browser.selected.weekdayName)'s leaderboard")
            if model.friends.isEmpty {
                ContentUnavailableView {
                    Label("No friends yet", systemImage: "person.2")
                } description: {
                    Text("Invite a friend to compare today's walking distance.")
                } actions: {
                    Button("Add a friend") { showingAddFriend = true }.buttonStyle(.pixel)
                }
            } else {
                ForEach(entries) { entry in
                    LeaderboardRow(entry: entry)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard entry.participant.isPlaceable else { return }
                            withAnimation(.trackFocus) {
                                model.trackFocus.focus(on: entry.participant.id, currentUserID: model.currentUserID)
                            }
                        }
                        .contextMenu {
                            if !entry.participant.isCurrentUser {
                                Button("Show on track", systemImage: "scope") {
                                    model.trackFocus.focus(on: entry.participant.id, currentUserID: model.currentUserID)
                                }
                                .disabled(!entry.participant.isPlaceable)
                                Button("Remove friend", systemImage: "person.badge.minus", role: .destructive) {
                                    pendingRemoval = entry.participant
                                }
                                Button("Report…", systemImage: "exclamationmark.bubble") {
                                    reporting = .player(entry.participant.id, name: entry.participant.name)
                                }
                                Button("Block", systemImage: "hand.raised", role: .destructive) {
                                    pendingBlock = entry.participant
                                }
                            }
                        }
                    if entry.id != entries.last?.id {
                        Divider().overlay(Theme.Palette.ink)
                    }
                }
                Text("Only distances recorded by Apple Health are ranked. Estimated distances are shown but unranked.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.creamDim)
            }
        }
        .pixelPanel()
    }

    private var privacyNote: some View {
        Label {
            Text("Friends see your daily step and distance totals. The Daily Leaderboard can show your username, walker and distance to all players unless you hide it in Profile. Walkscape never uses or shares your location — the track compares distance walked, not where anyone is.")
        } icon: {
            Image(systemName: "lock.shield")
        }
        .font(Theme.Typography.caption)
        .foregroundStyle(Theme.Palette.creamDim)
    }
}

/// Details for the focused friend, with "Back to me".
private struct FocusCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let id = model.trackFocus.focusedFriendID,
               let friend = model.trackParticipants.first(where: { $0.id == id }),
               let meters = friend.distanceMeters {
                let gap = meters - (model.me.distanceMeters ?? 0)
                let zone = model.engine.catalog.zone(forMeters: meters)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    HStack(spacing: Theme.Spacing.m) {
                        AvatarPortrait(avatarID: friend.avatarID, outfit: model.outfit(for: friend.id), size: 48, ring: Theme.Palette.gold)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(friend.name).font(Theme.Typography.title).foregroundStyle(Theme.Palette.cream)
                            Text("\((friend.isDistanceEstimated ? "≈" : "") + DistanceFormatting.kilometres(meters)) today · \(zone.name)")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.Palette.creamDim)
                        }
                        Spacer()
                    }
                    Text(GapText.comparison(name: friend.name, gap: gap))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Palette.cream)
                    HStack {
                        Text("You: \(DistanceFormatting.kilometres(model.distanceMeters))")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.gold)
                        Spacer()
                        BackToMeButton { withAnimation(.trackFocus) { model.trackFocus.backToMe() } }
                    }
                }
                .pixelPanel(fill: Theme.Palette.forestRaised)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if case .free(let center, let span) = model.trackFocus.focus {
                HStack {
                    Text("Exploring \(DistanceFormatting.kilometres(max(0, center - span / 2)))–\(DistanceFormatting.kilometres(center + span / 2))")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.creamDim)
                    Spacer()
                    BackToMeButton { withAnimation(.trackFocus) { model.trackFocus.backToMe() } }
                }
                .pixelPanel(padding: Theme.Spacing.m)
            }
        }
        .animation(.trackFocus, value: model.trackFocus)
    }
}

/// Shown on the Social tab when the backend is configured but nobody is signed in.
struct SignInCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Label("Walk with friends", systemImage: "person.2.fill")
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.gold)
            Text("Sign in to add friends and see everyone's daily distance on a shared trail. Only your username, walker and daily totals are shared — never your location.")
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.cream.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            WalkscapeSignInButton()
        }
        .pixelPanel(fill: Theme.Palette.forestRaised)
    }
}

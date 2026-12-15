import SwiftUI
import WalkscapeDomain

// MARK: - Challenges list (the "Challenges" option of the Social dropdown)

/// Step challenges: a private race of up to 4 weeks with people who aren't
/// your friends (coworkers, a class, a club). People ask to join with a code
/// and the creator lets them in. Members only see each other's challenge totals.
struct ChallengesSection: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false
    @State private var joining: JoinRequest?
    @State private var opened: StepChallenge?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if model.usesSampleFriends {
                ContentUnavailableView {
                    Label("Challenges need an account", systemImage: "flag.checkered")
                } description: {
                    Text("This preview build has no server, so there are no real challenges to join.")
                }
                .foregroundStyle(Theme.Palette.cream)
            } else if !model.isSignedIn {
                SignInCard()
                Text("Step challenges are private races on the Walkscape server. Sign in with Apple to start or join one.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.creamDim)
            } else {
                if !model.challengeInvites.isEmpty {
                    SectionHeader(title: "Invites") {
                        Text("\(model.challengeInvites.count)")
                            .font(Theme.Typography.caption.monospacedDigit())
                            .foregroundStyle(Theme.Palette.ember)
                    }
                    ForEach(model.challengeInvites) { ChallengeInviteRow(invite: $0) }
                }
                if model.challenges.isEmpty && model.challengeInvites.isEmpty {
                    emptyState
                } else if !model.challenges.isEmpty {
                    let open = model.challenges.filter { !isFinished($0) }
                    let finished = model.challenges.filter(isFinished)
                    if !open.isEmpty {
                        SectionHeader(title: "Your challenges") {
                            Text("\(open.count)/\(ChallengeRules.maxOpen)")
                                .font(Theme.Typography.caption.monospacedDigit())
                                .foregroundStyle(Theme.Palette.creamDim)
                        }
                        ForEach(open) { challenge in
                            Button { opened = challenge } label: { ChallengeRow(challenge: challenge, today: model.today) }
                                .buttonStyle(.plain)
                        }
                    }
                    if !finished.isEmpty {
                        SectionHeader(title: "Finished")
                        ForEach(finished) { challenge in
                            Button { opened = challenge } label: { ChallengeRow(challenge: challenge, today: model.today) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                actions
                if let error = model.challengesError {
                    Label(error, systemImage: "wifi.exclamationmark")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.ember)
                }
                Text("Challenge members see your username, walker, and your step and distance totals for the challenge's dates only. They aren't your friends: they can't see your daily trail, and you don't see theirs.")
                    .font(Theme.Typography.micro)
                    .foregroundStyle(Theme.Palette.creamDim.opacity(0.85))
            }
        }
        .task { if model.isSignedIn && !model.hasLoadedChallenges { await model.refreshChallenges() } }
        .sheet(isPresented: $creating) { CreateChallengeSheet() }
        .sheet(item: $joining) { JoinChallengeSheet(start: $0) }
        .sheet(item: $opened) { challenge in ChallengeDashboardView(challengeID: challenge.id) }
    }

    private func isFinished(_ challenge: StepChallenge) -> Bool { challenge.phase(on: model.today) == .finished }

    private var openCount: Int { model.challenges.filter { !isFinished($0) }.count }

    private var emptyState: some View {
        VStack(spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.s) {
                ForEach(["boot", "star", "medal"], id: \.self) { ItemIcon(spriteID: $0, pixel: 3) }
            }
            Text("No challenges yet")
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.Palette.cream)
            Text("Start a 1 to 4 week step race with coworkers, classmates or anyone else, without adding them as friends. Share the code, accept who joins, and see who walks the most.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.creamDim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .pixelPanel(fill: Theme.Palette.forestRaised)
    }

    private var actions: some View {
        let full = openCount >= ChallengeRules.maxOpen
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                Button { creating = true } label: {
                    CoinPriceLabel(text: "Start a challenge", price: CreationCosts.challenge)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pixel)
                .disabled(full)
                Button { joining = JoinRequest(code: "") } label: {
                    Label("Join", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.pixelSecondary)
                .disabled(full)
            }
            Text(full ? ChallengeError.limitReached.message
                      : "Joining is free; the creator accepts each request. You can be in \(ChallengeRules.maxOpen) at once.")
                .font(Theme.Typography.micro)
                .foregroundStyle(full ? Theme.Palette.ember : Theme.Palette.creamDim)
        }
    }
}

/// A friend's invite, answered right here.
private struct ChallengeInviteRow: View {
    @Environment(AppModel.self) private var model
    let invite: ChallengeInvite
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                GroupEmblem(spriteID: "star", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(invite.name)
                        .font(Theme.Typography.headline)
                        .foregroundStyle(Theme.Palette.cream)
                        .lineLimit(1)
                    Text("@\(invite.inviterName) invited you · \(ChallengeRules.lengthText(start: invite.start, end: invite.end))")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.gold)
                    Text("\(invite.start.displayDate) to \(invite.end.displayDate) · \(invite.memberCount == 1 ? "1 walker" : "\(invite.memberCount) walkers")")
                        .font(Theme.Typography.micro)
                        .foregroundStyle(Theme.Palette.creamDim)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: Theme.Spacing.m) {
                Button("Decline") { answer(false) }
                    .buttonStyle(.pixelQuiet)
                Button { answer(true) } label: {
                    Group { if isWorking { ProgressView().tint(Theme.Palette.ink) } else { Text("Join challenge") } }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pixel)
            }
            .disabled(isWorking)
            Text("If you join, members will see your step and distance totals for the challenge's dates. Joining is free.")
                .font(Theme.Typography.micro)
                .foregroundStyle(Theme.Palette.creamDim)
            if let error {
                Text(error).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.ember)
            }
        }
        .pixelPanel(fill: Theme.Palette.forestRaised)
    }

    private func answer(_ accept: Bool) {
        isWorking = true
        error = nil
        Task {
            error = await model.respond(to: invite, accept: accept)
            isWorking = false
        }
    }
}

/// The player's friends, each with an Invite button (or where they stand).
private struct InviteFriendsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let challenge: StepChallenge
    @State private var statuses: [UserID: FriendChallengeStatus] = [:]
    @State private var working: Set<UserID> = []
    @State private var error: String?
    @State private var search = ""

    private var friends: [FriendSummary] {
        let sorted = model.friends.sorted { $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending }
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? sorted : sorted.filter { $0.username.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    if model.friends.isEmpty {
                        ContentUnavailableView {
                            Label("No friends yet", systemImage: "person.2")
                        } description: {
                            Text("Add friends in Social › Friends to invite them here, or share the challenge code with anyone.")
                        }
                        .foregroundStyle(Theme.Palette.cream)
                    } else {
                        Text(challenge.isOwner
                             ? "Friends you invite join as soon as they accept."
                             : "When a friend accepts, the challenge's creator still has to let them in.")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.creamDim)
                        if model.friends.count > 8 {
                            TextField("Search friends", text: $search)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .modifier(PixelFieldStyle())
                        }
                        ForEach(friends) { friend in
                            row(friend)
                            Divider().overlay(Theme.Palette.ink)
                        }
                    }
                    if let error {
                        Text(error).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.ember)
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Palette.night.ignoresSafeArea())
            .navigationTitle("Invite friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.Palette.night, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.foregroundStyle(Theme.Palette.gold) }
            }
            .task {
                if model.friends.isEmpty { await model.refreshFriends() }
                if case .success(let loaded) = await model.challengeFriendStatuses(challenge) { statuses = loaded }
            }
        }
    }

    private func row(_ friend: FriendSummary) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            AvatarPortrait(avatarID: friend.avatarID, outfit: model.outfit(for: friend.userID), size: 40)
            Text(friend.username)
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.cream)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let status = statuses[friend.userID] {
                Label(status.label, systemImage: status == .active ? "checkmark.seal.fill" : "paperplane.fill")
                    .font(Theme.Typography.micro)
                    .foregroundStyle(status == .active ? Theme.Palette.gold : Theme.Palette.creamDim)
                    .lineLimit(1)
            } else if working.contains(friend.userID) {
                ProgressView().tint(Theme.Palette.gold)
            } else {
                Button { invite(friend) } label: { Label("Invite", systemImage: "paperplane") }
                    .buttonStyle(.pixel)
                    .accessibilityLabel("Invite \(friend.username)")
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
    }

    private func invite(_ friend: FriendSummary) {
        working.insert(friend.userID)
        error = nil
        Task {
            switch await model.inviteToChallenge(friend.userID, challenge) {
            case .success(let status): statuses[friend.userID] = status
            case .failure(let failure): error = failure.message
            }
            working.remove(friend.userID)
        }
    }
}

private struct ChallengeRow: View {
    let challenge: StepChallenge
    let today: LocalDay

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                GroupEmblem(spriteID: "star", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(challenge.name)
                            .font(Theme.Typography.headline)
                            .foregroundStyle(Theme.Palette.cream)
                            .lineLimit(1)
                        if challenge.isOwner {
                            Image(systemName: "crown.fill").font(.caption2).foregroundStyle(Theme.Palette.gold)
                        }
                    }
                    Text(subtitle)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(challenge.status == .pending ? Theme.Palette.gold : Theme.Palette.creamDim)
                }
                Spacer(minLength: 0)
                if challenge.isOwner && challenge.pendingCount > 0 {
                    Text("\(challenge.pendingCount)")
                        .font(.system(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.Palette.ink)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.Palette.ember))
                        .accessibilityLabel("\(challenge.pendingCount) waiting to join")
                }
                Image(systemName: "chevron.right").foregroundStyle(Theme.Palette.creamDim)
            }
            if challenge.status == .active {
                PixelProgressBar(fraction: challenge.progress(on: today), segments: challenge.totalDays, height: 10)
                    .frame(height: 10)
            }
        }
        .pixelPanel()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the challenge")
    }

    private var subtitle: String {
        if challenge.status == .pending { return "Waiting for the creator to accept you" }
        let people = challenge.memberCount == 1 ? "1 walker" : "\(challenge.memberCount) walkers"
        return "\(challenge.phaseText(on: today)) · \(people)"
    }
}

// MARK: - Creating

private struct CreateChallengeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var start: LocalDay?
    @State private var end: LocalDay?
    @State private var isWorking = false
    @State private var error: String?
    @State private var confirming = false
    @State private var created: StepChallenge?
    /// Kept across retries of one attempt, so the challenge is made and paid for once.
    @State private var requestID = UUID()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if let created {
                        Text("\(created.name) is ready!")
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.Palette.cream)
                        Text("Share the code or QR code. When people ask to join, you'll accept them from the challenge.")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.creamDim)
                        ChallengeInviteCard(challenge: created)
                    } else {
                        form
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Palette.night.ignoresSafeArea())
            .navigationTitle(created == nil ? "New challenge" : "Challenge created")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.Palette.night, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(created == nil ? "Cancel" : "Done") { dismiss() }.foregroundStyle(Theme.Palette.gold)
                }
            }
            .confirmationDialog("Start \(ChallengeRules.cleanName(name) ?? name) for \(CreationCosts.challenge) coins?",
                                isPresented: $confirming, titleVisibility: .visible) {
                Button("Start for \(CreationCosts.challenge) coins") { create() }
            } message: {
                Text("\(CreationCosts.challenge) coins will be taken from your \(model.spendableCoins). Joining is free for everyone else.")
            }
            .onAppear {
                if start == nil { start = model.today }
                if end == nil { end = ChallengeRules.endDay(start: model.today, days: 14) }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }

    private var form: some View {
        let cleanName = ChallengeRules.cleanName(name)
        let affordable = model.spendableCoins >= CreationCosts.challenge
        let today = model.today
        let first = start ?? today
        let last = ChallengeRules.clampEnd(end ?? ChallengeRules.endDay(start: first, days: 14), start: first)
        let validDates = ChallengeRules.isValid(start: first, end: last, today: today)
        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            Eyebrow("Name")
            TextField("e.g. Office Step-Off", text: $name)
                .textInputAutocapitalization(.words)
                .modifier(PixelFieldStyle())
            Text("3–40 letters, numbers, spaces and & . , ' ! ( ) -")
                .font(Theme.Typography.micro)
                .foregroundStyle(cleanName == nil && !name.isEmpty ? Theme.Palette.ember : Theme.Palette.creamDim)

            Eyebrow("Dates")
            VStack(spacing: Theme.Spacing.s) {
                dateRow("Starts", day: first, in: ChallengeRules.startRange(today: today)) { picked in
                    let length = first.days(until: last) + 1
                    start = picked
                    // Keep the same length when the start moves.
                    end = ChallengeRules.clampEnd(ChallengeRules.endDay(start: picked, days: length), start: picked)
                }
                Divider().overlay(Theme.Palette.ink)
                dateRow("Ends", day: last, in: ChallengeRules.endRange(start: first)) { picked in
                    end = picked
                }
            }
            .pixelPanel(padding: Theme.Spacing.m)

            Eyebrow("Quick length")
            HStack(spacing: Theme.Spacing.s) {
                ForEach(ChallengeRules.presetLengths, id: \.self) { days in
                    let selected = first.days(until: last) + 1 == days
                    Button { end = ChallengeRules.endDay(start: first, days: days) } label: {
                        Text(days == 7 ? "1 wk" : "\(days / 7) wks")
                            .font(Theme.Typography.caption)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Theme.Spacing.s)
                            .foregroundStyle(selected ? Theme.Palette.ink : Theme.Palette.cream)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.s)
                                .fill(selected ? Theme.Palette.gold : Theme.Palette.forestRaised))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.s).strokeBorder(Theme.Palette.ink, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(days == 7 ? "1 week" : "\(days / 7) weeks")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            Label("\(ChallengeRules.lengthText(start: first, end: last)): \(first.displayDate) to \(last.displayDate)",
                  systemImage: "calendar")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.gold)
            Text("Challenges last 1 day to 4 weeks and can start up to \(ChallengeRules.latestStartOffset) days ahead. Everyone's steps count on these calendar days, in their own time zone. Most steps wins.")
                .font(Theme.Typography.micro)
                .foregroundStyle(Theme.Palette.creamDim)

            CreationCostRow(cost: CreationCosts.challenge, balance: model.spendableCoins)
            if let error {
                Text(error)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.ember)
            }
            Button { confirming = true } label: {
                Group {
                    if isWorking { ProgressView().tint(Theme.Palette.ink) } else {
                        CoinPriceLabel(text: "Start challenge", price: CreationCosts.challenge)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pixel)
            .disabled(cleanName == nil || !affordable || !validDates || isWorking)
            .opacity(cleanName != nil && affordable && validDates ? 1 : 0.5)
        }
    }

    /// A label and a date that opens a small calendar when tapped.
    private func dateRow(_ title: String, day: LocalDay, in range: ClosedRange<LocalDay>,
                         set: @escaping (LocalDay) -> Void) -> some View {
        let binding = Binding<Date>(
            get: { day.interval(in: .current).start },
            set: { set(LocalDay(date: $0, timeZone: .current)) })
        let bounds = range.lowerBound.interval(in: .current).start...range.upperBound.interval(in: .current).start
        return DatePicker(selection: binding, in: bounds, displayedComponents: .date) {
            Text(title)
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.cream)
        }
        .datePickerStyle(.compact)
        .tint(Theme.Palette.gold)
        .colorScheme(.dark)
    }

    private func create() {
        guard let cleanName = ChallengeRules.cleanName(name) else { return }
        let first = start ?? model.today
        let last = ChallengeRules.clampEnd(end ?? ChallengeRules.endDay(start: first, days: 14), start: first)
        isWorking = true
        error = nil
        Task {
            let result = await model.createChallenge(requestID: requestID, name: cleanName, start: first, end: last)
            isWorking = false
            switch result {
            case .success(let id):
                requestID = UUID()
                created = model.challenges.first { $0.id == id }
                if created == nil { dismiss() }
            case .failure(let failure):
                error = failure.message
            }
        }
    }
}

// MARK: - Inviting

/// The code, copy and share buttons, and a QR code.
struct ChallengeInviteCard: View {
    let challenge: StepChallenge
    @State private var copied = false
    @State private var invitingFriends = false

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            Eyebrow("Challenge code", color: Theme.Palette.gold)
            Text(challenge.joinCode)
                .font(.system(size: 34, weight: .heavy, design: .monospaced))
                .tracking(6)
                .foregroundStyle(Theme.Palette.cream)
                .textSelection(.enabled)
                .accessibilityLabel("Challenge code \(challenge.joinCode.map(String.init).joined(separator: " "))")
            if let qr = QRCode.image(for: ChallengeRules.qrPayload(code: challenge.joinCode)) {
                Image(decorative: qr, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 150, height: 150)
                    .padding(Theme.Spacing.s)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.s).fill(Color.white))
                    .accessibilityLabel("QR code to join \(challenge.name). Scan it from Social › Challenges › Join.")
            }
            Button { invitingFriends = true } label: {
                Label("Invite friends", systemImage: "person.2.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.pixel)
            HStack(spacing: Theme.Spacing.m) {
                Button {
                    UIPasteboard.general.string = challenge.joinCode
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.pixelSecondary)
                ShareLink(item: "Join my Walkscape step challenge \u{201C}\(challenge.name)\u{201D} (\(challenge.start.displayDate) to \(challenge.end.displayDate))! In Walkscape, go to Social › Challenges › Join and enter \(challenge.joinCode).") {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pixel)
            }
            Text("Friends you invite can join from their Challenges list. Anyone else with the code can ask to join, and the creator accepts them.")
                .font(Theme.Typography.micro)
                .foregroundStyle(Theme.Palette.creamDim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .pixelPanel(fill: Theme.Palette.forestRaised)
        .sensoryFeedback(.success, trigger: copied)
        .sheet(isPresented: $invitingFriends) { InviteFriendsSheet(challenge: challenge) }
    }
}

// MARK: - Joining

private struct JoinChallengeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let start: JoinRequest
    @State private var code = ""
    @State private var preview: ChallengePreview?
    @State private var error: String?
    @State private var isWorking = false
    @State private var scanning = false
    @State private var sent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    Text("Enter the six-character code from the challenge's creator, or scan their QR code.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.creamDim)
                    HStack(spacing: Theme.Spacing.s) {
                        TextField("ABC123", text: $code)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 22, weight: .heavy, design: .monospaced))
                            .modifier(PixelFieldStyle())
                            .onChange(of: code) { preview = nil; error = nil; sent = false }
                        Button { scanning = true } label: { Image(systemName: "qrcode.viewfinder").font(.title2) }
                            .buttonStyle(.pixelSecondary)
                            .accessibilityLabel("Scan a QR code")
                    }
                    Button("Find challenge") { lookUp() }
                        .buttonStyle(.pixel)
                        .disabled(ChallengeRules.code(from: code) == nil || isWorking)
                    if let preview { previewCard(preview) }
                    if let error {
                        Text(error)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.ember)
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Palette.night.ignoresSafeArea())
            .navigationTitle("Join a challenge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.Palette.night, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(sent ? "Done" : "Cancel") { dismiss() }.foregroundStyle(Theme.Palette.gold)
                }
            }
            .sheet(isPresented: $scanning) {
                QRScannerSheet(title: "Scan a challenge code") { scanned in
                    scanning = false
                    if let found = ChallengeRules.code(from: scanned) {
                        code = found
                        lookUp()
                    } else {
                        error = "That QR code isn't a Walkscape challenge code."
                    }
                }
            }
            .onAppear { if code.isEmpty { code = start.code } }
        }
    }

    private func previewCard(_ preview: ChallengePreview) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                GroupEmblem(spriteID: "star", size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preview.name)
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.Palette.cream)
                    Text("\(ChallengeRules.lengthText(start: preview.start, end: preview.end)) step challenge")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.creamDim)
                }
            }
            Label("\(preview.start.displayDate) to \(preview.end.displayDate)", systemImage: "calendar")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.gold)
            Label(preview.ownerName.isEmpty
                  ? "\(preview.memberCount) walking"
                  : "Started by \(preview.ownerName) · \(preview.memberCount) walking",
                  systemImage: "person.3.fill")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.creamDim)
            switch preview.myStatus {
            case .active?:
                Label("You're already in this challenge", systemImage: "checkmark.seal.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.gold)
            case .pending?:
                Label("Request sent. \(ownerName(preview)) will let you in.", systemImage: "hourglass")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.gold)
            case nil:
                Text("If you're accepted, members will see your username, walker, and your step and distance totals for the challenge's dates. They won't become your friends. Joining is free.")
                    .font(Theme.Typography.micro)
                    .foregroundStyle(Theme.Palette.creamDim)
                Button { ask(preview) } label: {
                    Group { if isWorking { ProgressView().tint(Theme.Palette.ink) } else { Text("Ask to join") } }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pixel)
                .disabled(isWorking)
            }
        }
        .pixelPanel(fill: Theme.Palette.forestRaised)
    }

    private func ownerName(_ preview: ChallengePreview) -> String {
        preview.ownerName.isEmpty ? "The creator" : preview.ownerName
    }

    private func ask(_ preview: ChallengePreview) {
        isWorking = true
        error = nil
        Task {
            let result = await model.requestToJoinChallenge(code: preview.code)
            isWorking = false
            switch result {
            case .success(let status):
                sent = true
                self.preview = ChallengePreview(id: preview.id, code: preview.code, name: preview.name, start: preview.start,
                                                end: preview.end, weeks: preview.weeks, memberCount: preview.memberCount,
                                                ownerName: preview.ownerName, myStatus: status)
            case .failure(let failure):
                error = failure.message
            }
        }
    }

    private func lookUp() {
        guard let valid = ChallengeRules.code(from: code) else {
            error = "Codes are six letters and numbers."
            return
        }
        isWorking = true
        error = nil
        Task {
            let result = await model.previewChallenge(code: valid)
            isWorking = false
            switch result {
            case .success(let found?): preview = found
            case .success(nil): error = ChallengeError.notFound.message
            case .failure(let failure): error = failure.message
            }
        }
    }
}

// MARK: - One challenge

/// A challenge: everyone on the shared trail by their challenge distance, the
/// standings by steps, and (for the creator) requests and the invite.
struct ChallengeDashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let challengeID: String
    @State private var standings: [ChallengeStanding]?
    @State private var requests: [ChallengeRequest] = []
    @State private var loadError: String?
    @State private var message: String?
    @State private var confirmingLeave = false
    @State private var removing: ChallengeStanding?
    @State private var reporting: ReportTarget?
    @State private var blocking: ChallengeStanding?
    @State private var answering: Set<UserID> = []

    private var challenge: StepChallenge? { model.challenges.first { $0.id == challengeID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let challenge {
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        header(challenge)
                        if challenge.status == .pending {
                            waiting(challenge)
                        } else {
                            if challenge.isOwner && !requests.isEmpty { requestsSection(challenge) }
                            trail(challenge)
                            standingsSection(challenge)
                            if challenge.phase(on: model.today) != .finished { ChallengeInviteCard(challenge: challenge) }
                        }
                        Button(challenge.status == .pending ? "Withdraw request" : "Leave challenge", role: .destructive) {
                            confirmingLeave = true
                        }
                        .buttonStyle(.pixelQuiet)
                        if !challenge.isOwner {
                            Button("Report this challenge", systemImage: "exclamationmark.bubble") {
                                reporting = ReportTarget(kind: .challenge, targetID: challenge.id, name: challenge.name)
                            }
                            .buttonStyle(.pixelQuiet)
                        }
                        if let message {
                            Text(message)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.Palette.ember)
                        }
                    }
                    .padding(Theme.Spacing.l)
                } else {
                    ContentUnavailableView("Not in this challenge", systemImage: "flag.checkered",
                                           description: Text("You've left this challenge, or it has closed."))
                        .foregroundStyle(Theme.Palette.cream)
                        .padding(.top, Theme.Spacing.xxl)
                }
            }
            .background(Theme.Palette.night.ignoresSafeArea())
            .navigationTitle(challenge?.name ?? "Challenge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.Palette.night, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.foregroundStyle(Theme.Palette.gold) }
            }
            .refreshable { await load() }
            .task { await load() }
            .onAppear { model.trackFocus.backToMe() }
            .onDisappear { model.trackFocus.backToMe() }
            .sheet(item: $reporting) { ReportSheet(target: $0) }
            .confirmationDialog("Block @\(blocking?.username ?? "walker")?", isPresented: Binding(
                get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible, presenting: blocking) { standing in
                Button("Block", role: .destructive) { Task { await model.block(standing.userID) } }
            } message: { _ in
                Text("They're removed from your friends, can't send you requests, and are hidden everywhere in the app.")
            }
            .confirmationDialog(leaveTitle, isPresented: $confirmingLeave, titleVisibility: .visible) {
                Button(challenge?.status == .pending ? "Withdraw" : "Leave", role: .destructive) {
                    guard let challenge else { return }
                    Task {
                        message = await model.leaveChallenge(challenge)
                        if message == nil { dismiss() }
                    }
                }
            } message: {
                Text(leaveMessage)
            }
            .confirmationDialog("Remove \(removing?.username ?? "walker")?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    guard let challenge, let member = removing else { return }
                    Task {
                        message = await model.removeFromChallenge(member.userID, challenge)
                        await load()
                    }
                }
            } message: {
                Text("They'll leave the challenge. They could ask to join again with the code, and you'd have to accept them.")
            }
        }
    }

    private var leaveTitle: String {
        challenge?.status == .pending ? "Withdraw your request?" : "Leave \(challenge?.name ?? "this challenge")?"
    }

    private var leaveMessage: String {
        guard let challenge, challenge.status == .active else { return "You can ask again later with the code." }
        guard challenge.isOwner else { return "You can ask to join again later with the code." }
        return challenge.memberCount > 1
            ? "The walker who joined earliest becomes the creator and answers requests."
            : "You're the only walker, so the challenge will close."
    }

    private func header(_ challenge: StepChallenge) -> some View {
        let today = model.today
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                GroupEmblem(spriteID: "star", size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(challenge.name)
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.Palette.cream)
                    Text("\(challenge.start.displayDate) to \(challenge.end.displayDate)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.creamDim)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Text(challenge.phaseText(on: today))
                Spacer()
                Text(challenge.memberCount == 1 ? "1 walker" : "\(challenge.memberCount) walkers")
            }
            .font(Theme.Typography.micro)
            .foregroundStyle(Theme.Palette.gold)
            PixelProgressBar(fraction: challenge.progress(on: today), segments: challenge.totalDays, height: 12)
                .frame(height: 12)
        }
        .pixelPanel(fill: Theme.Palette.forestRaised)
    }

    private func waiting(_ challenge: StepChallenge) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label("Waiting to be accepted", systemImage: "hourglass")
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.gold)
            Text("The creator will let you in. Once they do, you'll see everyone's steps here.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.creamDim)
        }
        .pixelPanel()
    }

    private func requestsSection(_ challenge: StepChallenge) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            SectionHeader(title: "Asking to join") {
                Text("\(requests.count)")
                    .font(Theme.Typography.caption.monospacedDigit())
                    .foregroundStyle(Theme.Palette.ember)
            }
            ForEach(requests) { request in
                HStack(spacing: Theme.Spacing.m) {
                    AvatarPortrait(avatarID: request.avatarID, size: 34)
                    Text(request.username)
                        .font(Theme.Typography.headline)
                        .foregroundStyle(Theme.Palette.cream)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button { answer(request, in: challenge, accept: false) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.pixelQuiet)
                        .accessibilityLabel("Decline \(request.username)")
                    Button { answer(request, in: challenge, accept: true) } label: { Label("Accept", systemImage: "checkmark") }
                        .buttonStyle(.pixel)
                }
                .disabled(answering.contains(request.userID))
                .opacity(answering.contains(request.userID) ? 0.5 : 1)
            }
            Text("Accepted walkers see everyone's challenge totals, and everyone sees theirs.")
                .font(Theme.Typography.micro)
                .foregroundStyle(Theme.Palette.creamDim)
        }
        .pixelPanel(fill: Theme.Palette.forestRaised)
    }

    @ViewBuilder private func trail(_ challenge: StepChallenge) -> some View {
        if let standings, !standings.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Eyebrow("Challenge trail", color: Theme.Palette.creamDim)
                FriendTrackView(style: .full, participants: standings.map(\.trackParticipant))
                Text("Everyone's distance since the challenge began. Drag to explore.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.creamDim)
            }
        }
    }

    @ViewBuilder private func standingsSection(_ challenge: StepChallenge) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            SectionHeader(title: challenge.phase(on: model.today) == .finished ? "Final standings" : "Standings")
            if let standings {
                if case .upcoming = challenge.phase(on: model.today) {
                    Text("Steps start counting on \(challenge.start.displayDate).")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.creamDim)
                }
                ForEach(standings.filter { !model.isBlocked($0.userID) }) { standing in
                    ChallengeStandingRow(standing: standing)
                        .contextMenu {
                            if !standing.isMe {
                                Button("Report…", systemImage: "exclamationmark.bubble") {
                                    reporting = .player(standing.userID, name: standing.username)
                                }
                                Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = standing }
                            }
                            if challenge.isOwner && !standing.isMe {
                                Button("Remove from challenge", systemImage: "person.badge.minus", role: .destructive) {
                                    removing = standing
                                }
                            }
                        }
                }
                if let gap = standings.stepsToNextPlace, challenge.phase(on: model.today) != .finished {
                    Text("\(DistanceFormatting.steps(gap)) more steps to move up a place.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.gold)
                }
                Text(challenge.isOwner
                     ? "Ranked by steps on the challenge days. Press and hold a walker to remove, report or block them."
                     : "Ranked by steps on the challenge days. Press and hold a walker to report or block them.")
                    .font(Theme.Typography.micro)
                    .foregroundStyle(Theme.Palette.creamDim)
            } else if let loadError {
                Label(loadError, systemImage: "wifi.exclamationmark")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.ember)
            } else {
                ProgressView().tint(Theme.Palette.gold).frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .pixelPanel()
    }

    private func answer(_ request: ChallengeRequest, in challenge: StepChallenge, accept: Bool) {
        answering.insert(request.userID)
        Task {
            message = await model.respond(to: request, in: challenge, accept: accept)
            answering.remove(request.userID)
            await load()
        }
    }

    private func load() async {
        await model.refreshChallenges()
        guard let challenge, challenge.status == .active else { return }
        switch await model.challengeStandings(challenge) {
        case .success(let loaded):
            standings = loaded
            loadError = nil
        case .failure(let error):
            loadError = error.message
        }
        if challenge.isOwner, case .success(let waiting) = await model.challengeRequests(challenge) {
            requests = waiting
        } else if !challenge.isOwner {
            requests = []
        }
    }
}

/// One walker's line: place, walker, name, steps, and today's steps and distance.
private struct ChallengeStandingRow: View {
    let standing: ChallengeStanding

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            RankBadge(rank: standing.rank, highlighted: true)
            AvatarPortrait(avatarID: standing.avatarID, size: 34, ring: standing.isMe ? Theme.Palette.gold : Theme.Palette.ink)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(standing.isMe ? "\(standing.username) (you)" : standing.username)
                        .font(Theme.Typography.headline)
                        .foregroundStyle(standing.isMe ? Theme.Palette.gold : Theme.Palette.cream)
                        .lineLimit(1)
                    if standing.isOwner {
                        Image(systemName: "crown.fill").font(.caption2).foregroundStyle(Theme.Palette.gold)
                    }
                }
                Text("\((standing.estimated ? "≈ " : "") + DistanceFormatting.kilometres(standing.meters)) · \(DistanceFormatting.steps(standing.todaySteps)) today")
                    .font(Theme.Typography.micro)
                    .foregroundStyle(Theme.Palette.creamDim)
                if standing.underReview {
                    Text("A day is being double-checked")
                        .font(Theme.Typography.micro)
                        .foregroundStyle(Theme.Palette.gold)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(DistanceFormatting.steps(standing.steps))
                    .font(Theme.Typography.stat)
                    .foregroundStyle(Theme.Palette.cream)
                Text("steps")
                    .font(Theme.Typography.micro)
                    .foregroundStyle(Theme.Palette.creamDim)
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .padding(.horizontal, Theme.Spacing.s)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.s)
            .fill(standing.isMe ? Theme.Palette.forestRaised : Color.clear))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(standing.rank), \(standing.isMe ? "You" : standing.username), \(standing.steps) steps, \(DistanceFormatting.kilometres(standing.meters)), \(standing.todaySteps) today")
    }
}

import Cocoa

// MARK: - GitHub API Models

struct GitHubEvent {
    let type: String
    let repo: String
    let description: String
    let date: Date
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var menu: NSMenu!
    let username = "eftexan"
    let dateFormatter = ISO8601DateFormatter()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.title = "GH"
            button.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        }

        menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        // Initial placeholder
        let loading = NSMenuItem(title: "Click to load...", action: nil, keyEquivalent: "")
        loading.isEnabled = false
        menu.addItem(loading)
    }

    // MARK: - NSMenuDelegate — fetch on open

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let loading = NSMenuItem(title: "Loading...", action: nil, keyEquivalent: "")
        loading.isEnabled = false
        menu.addItem(loading)

        fetchEvents { [weak self] events in
            DispatchQueue.main.async {
                self?.buildMenu(events: events)
            }
        }
    }

    // MARK: - Fetch GitHub Events

    func fetchEvents(completion: @escaping ([GitHubEvent]) -> Void) {
        // Fetch up to 3 pages (90 events) to cover a full week
        var allEvents: [GitHubEvent] = []
        let group = DispatchGroup()
        let oneWeekAgo = Date().addingTimeInterval(-7 * 24 * 3600)

        for page in 1...3 {
            guard let url = URL(string: "https://api.github.com/users/\(username)/events?per_page=30&page=\(page)") else { continue }
            group.enter()
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

            URLSession.shared.dataTask(with: request) { data, _, error in
                defer { group.leave() }
                guard let data = data, error == nil else { return }

                guard let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }

                for event in json {
                    guard let type = event["type"] as? String,
                          let repo = event["repo"] as? [String: Any],
                          let repoName = repo["name"] as? String,
                          let createdAt = event["created_at"] as? String,
                          let date = ISO8601DateFormatter().date(from: createdAt)
                    else { continue }

                    if date < oneWeekAgo { continue }

                    let desc = self.describeEvent(type: type, payload: event["payload"] as? [String: Any] ?? [:])
                    allEvents.append(GitHubEvent(type: type, repo: repoName, description: desc, date: date))
                }
            }.resume()
        }

        group.notify(queue: .main) {
            let sorted = allEvents.sorted { $0.date > $1.date }
            completion(sorted)
        }
    }

    // MARK: - Event Descriptions

    func describeEvent(type: String, payload: [String: Any]) -> String {
        switch type {
        case "PushEvent":
            let commits = payload["commits"] as? [[String: Any]] ?? []
            let count = commits.count
            let msg = (commits.first?["message"] as? String ?? "").components(separatedBy: "\n").first ?? ""
            let truncated = msg.count > 50 ? String(msg.prefix(50)) + "..." : msg
            return count == 1 ? "Pushed: \(truncated)" : "Pushed \(count) commits: \(truncated)"
        case "PullRequestEvent":
            let action = payload["action"] as? String ?? ""
            let pr = payload["pull_request"] as? [String: Any] ?? [:]
            let title = pr["title"] as? String ?? ""
            let truncated = title.count > 50 ? String(title.prefix(50)) + "..." : title
            return "PR \(action): \(truncated)"
        case "IssuesEvent":
            let action = payload["action"] as? String ?? ""
            let issue = payload["issue"] as? [String: Any] ?? [:]
            let title = issue["title"] as? String ?? ""
            let truncated = title.count > 50 ? String(title.prefix(50)) + "..." : title
            return "Issue \(action): \(truncated)"
        case "CreateEvent":
            let refType = payload["ref_type"] as? String ?? ""
            let ref = payload["ref"] as? String ?? ""
            return ref.isEmpty ? "Created \(refType)" : "Created \(refType): \(ref)"
        case "DeleteEvent":
            let refType = payload["ref_type"] as? String ?? ""
            let ref = payload["ref"] as? String ?? ""
            return "Deleted \(refType): \(ref)"
        case "ForkEvent":
            return "Forked repo"
        case "WatchEvent":
            return "Starred repo"
        case "IssueCommentEvent":
            let action = payload["action"] as? String ?? ""
            return "Comment \(action) on issue"
        case "PullRequestReviewEvent":
            return "Reviewed a PR"
        case "ReleaseEvent":
            let action = payload["action"] as? String ?? ""
            let release = payload["release"] as? [String: Any] ?? [:]
            let tag = release["tag_name"] as? String ?? ""
            return "Release \(action): \(tag)"
        default:
            return type.replacingOccurrences(of: "Event", with: "")
        }
    }

    // MARK: - Build Menu

    func buildMenu(events: [GitHubEvent]) {
        menu.removeAllItems()

        if events.isEmpty {
            let noActivity = NSMenuItem(title: "No activity this week", action: nil, keyEquivalent: "")
            noActivity.isEnabled = false
            menu.addItem(noActivity)
            menu.addItem(NSMenuItem.separator())
            addFooter()
            return
        }

        // Group by day
        var currentDay: String?
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "EEEE, MMM d"

        for event in events {
            let dayString = dayFormatter.string(from: event.date)

            if dayString != currentDay {
                if currentDay != nil {
                    menu.addItem(NSMenuItem.separator())
                }
                currentDay = dayString

                let header = NSMenuItem(title: "  \(dayString)", action: nil, keyEquivalent: "")
                header.isEnabled = false
                if let font = NSFont.systemFont(ofSize: 12, weight: .bold) as NSFont? {
                    header.attributedTitle = NSAttributedString(
                        string: dayString,
                        attributes: [
                            .font: font,
                            .foregroundColor: NSColor.labelColor
                        ]
                    )
                }
                menu.addItem(header)
            }

            // Repo short name
            let shortRepo = event.repo.components(separatedBy: "/").last ?? event.repo
            let icon = iconForEvent(event.type)
            let timeAgo = relativeTime(from: event.date)

            let title = "\(icon) \(shortRepo) - \(event.description)  (\(timeAgo))"
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false

            if let font = NSFont.systemFont(ofSize: 11, weight: .regular) as NSFont? {
                item.attributedTitle = NSAttributedString(
                    string: title,
                    attributes: [
                        .font: font,
                        .foregroundColor: NSColor.secondaryLabelColor
                    ]
                )
            }
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())
        addFooter()
    }

    func addFooter() {
        let refreshItem = NSMenuItem(title: "Refresh", action: #selector(refresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Helpers

    func iconForEvent(_ type: String) -> String {
        switch type {
        case "PushEvent": return "\u{2B06}" // up arrow
        case "PullRequestEvent": return "\u{1F500}" // shuffle
        case "IssuesEvent": return "\u{26A0}" // warning
        case "CreateEvent": return "\u{2728}" // sparkles
        case "DeleteEvent": return "\u{1F5D1}" // wastebasket
        case "ForkEvent": return "\u{1F500}" // shuffle
        case "WatchEvent": return "\u{2B50}" // star
        case "IssueCommentEvent": return "\u{1F4AC}" // speech bubble
        case "PullRequestReviewEvent": return "\u{1F440}" // eyes
        case "ReleaseEvent": return "\u{1F3F7}" // label
        default: return "\u{25CF}" // bullet
        }
    }

    func relativeTime(from date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return "\(days)d ago"
    }

    // MARK: - Actions

    @objc func refresh() {
        // Close and re-open triggers menuWillOpen
        menu.cancelTracking()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.statusItem.button?.performClick(nil)
        }
    }

    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - Main

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu bar only, no dock icon
app.run()

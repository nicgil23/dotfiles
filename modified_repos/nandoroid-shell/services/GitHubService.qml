pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

/**
 * GitHubService.qml
 * Shared singleton for GitHub profile, repos, and contribution heatmap.
 * Deduplicates requests across monitors and caches results to disk for 30m.
 */
Singleton {
    id: root

    readonly property string username: (Config.ready && Config.options.github) ? (Config.options.github.githubUsername || "") : ""
    readonly property string token: (Config.ready && Config.options.github) ? (Config.options.github.githubToken || "") : ""
    readonly property string _cachePath: Directories.genericCache + "/nandoroid/github_cache.json"
    readonly property real _cacheTtlMs: 30 * 60 * 1000

    property var profile: null
    property var contribWeeks: []
    property int totalContribs: 0
    property var repos: []
    property bool loading: false
    property string errorMsg: ""

    property double _fetchedAt: 0
    property string _cachedUser: ""
    property int _pendingCount: 0
    property bool _cacheLoaded: false

    // ── Derived data (API used by the v1.6 DesktopGithubWidget) ──
    readonly property string errorMessage: root.errorMsg
    readonly property var user: ({
        login: root.profile ? (root.profile.login || "") : "",
        name: root.profile ? (root.profile.name || root.profile.login || "") : "",
        avatarUrl: root.profile ? (root.profile.avatar_url || "") : "",
        bio: root.profile ? (root.profile.bio || "") : "",
        followers: root.profile ? (root.profile.followers || 0) : 0,
        following: root.profile ? (root.profile.following || 0) : 0,
        publicRepos: root.profile ? (root.profile.public_repos || 0) : 0
    })
    readonly property int totalStars: {
        let s = 0;
        for (const r of (root.repos || [])) s += (r && r.stargazers_count) ? r.stargazers_count : 0;
        return s;
    }
    readonly property int totalContributions: root.totalContribs
    // contributionDays: flat raw counts, index 0 = gridStartDate (a Sunday)
    property var contributionDays: []
    property string gridStartDate: ""
    property int streak: 0

    function _fmtDate(d) {
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
    }

    // Flattens the GraphQL calendar (Sun-first weeks, last day = today).
    // Older caches lack per-day `date`, so dates are derived from today.
    function _rebuildDerived() {
        const weeks = root.contribWeeks || [];
        const days = [];
        for (const w of weeks) {
            for (const d of (w.contributionDays || [])) days.push(d);
        }
        if (days.length === 0) {
            root.contributionDays = [];
            root.gridStartDate = "";
            root.streak = 0;
            return;
        }
        let start;
        if (days[0].date) {
            const p = String(days[0].date).split("-");
            start = new Date(+p[0], +p[1] - 1, +p[2]);
        } else {
            start = new Date();
            start.setHours(0, 0, 0, 0);
            start.setDate(start.getDate() - (days.length - 1));
        }
        root.gridStartDate = root._fmtDate(start);
        root.contributionDays = days.map(d => Number(d.contributionCount) || 0);

        // Current streak: count back from today (allow today to still be 0).
        const counts = root.contributionDays;
        let i = counts.length - 1;
        if (i >= 0 && counts[i] === 0) i--;
        let s = 0;
        while (i >= 0 && counts[i] > 0) { s++; i--; }
        root.streak = s;
    }
    onContribWeeksChanged: root._rebuildDerived()

    function refresh() {
        root.fetch(true);
    }

    // Keep the desktop widget fed (cache TTL still applies in fetch()).
    readonly property bool widgetEnabled: Config.ready
        && Config.options.appearance && Config.options.appearance.githubWidget
        && Config.options.appearance.githubWidget.showOnDesktop

    Timer {
        id: autoRefreshTimer
        interval: 30 * 60 * 1000
        running: root.widgetEnabled && root._cacheLoaded && root.username !== ""
        repeat: true
        triggeredOnStart: true
        onTriggered: root.fetch(false)
    }

    onTokenChanged: {
        if (root.widgetEnabled && root.username) Qt.callLater(() => root.fetch(true));
    }

    function _saveCache() {
        if (!root.username || !root.profile) return;
        const payload = JSON.stringify({
            username: root.username,
            fetchedAt: root._fetchedAt,
            profile: root.profile,
            repos: root.repos,
            totalContribs: root.totalContribs,
            contribWeeks: root.contribWeeks
        });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._cachePath
        ]);
    }

    function _markDone() {
        root._pendingCount = Math.max(0, root._pendingCount - 1);
        if (root._pendingCount === 0) {
            root.loading = false;
            if (root.profile) {
                root._fetchedAt = Date.now();
                root._cachedUser = root.username;
                root._saveCache();
            }
        }
    }

    function fetch(force = false) {
        if (!root.username) return;
        if (root.loading) return;

        if (!force && root.profile !== null && root._cachedUser === root.username) {
            const age = Date.now() - root._fetchedAt;
            if (age >= 0 && age < root._cacheTtlMs) {
                return;
            }
        }

        root.loading = true;
        root.errorMsg = "";
        root._pendingCount = 3;

        profileProc.running = false;
        reposProc.running = false;
        contribProc.running = false;
        profileProc.running = true;
        reposProc.running = true;
        contribProc.running = true;
    }

    onUsernameChanged: {
        if (root.username && root._cachedUser !== root.username) {
            root.profile = null;
            root.repos = [];
            root.contribWeeks = [];
            root.totalContribs = 0;
            root._fetchedAt = 0;
            if (root.widgetEnabled) Qt.callLater(() => root.fetch(false));
        }
    }

    FileView {
        id: cacheFile
        path: "file://" + root._cachePath
        onLoaded: {
            root._cacheLoaded = true;
            try {
                const parsed = JSON.parse(text());
                if (parsed && parsed.username && parsed.username === root.username && parsed.profile) {
                    root._cachedUser = parsed.username;
                    root._fetchedAt = Number(parsed.fetchedAt) || 0;
                    root.profile = parsed.profile;
                    root.repos = Array.isArray(parsed.repos) ? parsed.repos : [];
                    root.totalContribs = Number(parsed.totalContribs) || 0;
                    root.contribWeeks = Array.isArray(parsed.contribWeeks) ? parsed.contribWeeks : [];
                }
            } catch (e) {}
        }
        onLoadFailed: () => {
            root._cacheLoaded = true;
        }
    }

    Process {
        id: profileProc
        command: root.token !== ""
            ? ["curl", "-sf", "-H", "Authorization: token " + root.token, "https://api.github.com/users/" + root.username]
            : ["curl", "-sf", "https://api.github.com/users/" + root.username]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text);
                    if (data.login) root.profile = data;
                    else root.errorMsg = data.message || "User not found";
                } catch (e) {
                    if (!root.profile) root.errorMsg = "Parse error";
                }
            }
        }
        onExited: (code) => {
            if (code !== 0 && !root.profile) root.errorMsg = "Request failed";
            root._markDone();
        }
    }

    Process {
        id: reposProc
        command: root.token !== ""
            ? ["curl", "-sf", "-H", "Authorization: token " + root.token, "https://api.github.com/users/" + root.username + "/repos?sort=updated&per_page=100"]
            : ["curl", "-sf", "https://api.github.com/users/" + root.username + "/repos?sort=updated&per_page=100"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text);
                    if (Array.isArray(data)) root.repos = data;
                } catch (e) {}
            }
        }
        onExited: () => root._markDone()
    }

    Process {
        id: contribProc
        command: root.token !== ""
            ? ["curl", "-sf", "-H", "Authorization: token " + root.token, "-X", "POST", "-d", JSON.stringify({ query: `query { user(login: "${root.username}") { contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { contributionCount color date } } } } } }` }), "https://api.github.com/graphql"]
            : ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (this.text.trim() === "") return;
                    const data = JSON.parse(this.text);
                    const cal = data.data.user.contributionsCollection.contributionCalendar;
                    root.totalContribs = cal.totalContributions;
                    root.contribWeeks = cal.weeks;
                } catch (e) {}
            }
        }
        onExited: () => root._markDone()
    }
}

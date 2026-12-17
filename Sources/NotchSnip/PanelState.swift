enum PanelTab: CaseIterable {
    case capture, draw, clipboard, settings
}

/// The welcome's pages, shown the first time the app opens.
enum WelcomeStep: Int, CaseIterable {
    case point, tools, allow, choices

    var next: WelcomeStep? { WelcomeStep(rawValue: rawValue + 1) }
    var previous: WelcomeStep? { WelcomeStep(rawValue: rawValue - 1) }
}

/// The rules for what the notch panel shows. It knows nothing about windows or the mouse,
/// so every rule can be tested on its own.
struct PanelState: Equatable {
    private(set) var isExpanded = false
    private(set) var tab = PanelTab.capture
    /// The feature in use. While this is set, the panel never hides on its own.
    private(set) var activeTab: PanelTab?
    /// Opened by shortcut, or being typed in. It stays until the user closes it, wherever the pointer is.
    private(set) var isHeldOpen = false
    /// A screenshot was just taken, and its small preview hangs from the notch.
    private(set) var showsPreview = false
    /// The welcome is open, on this page. It stays until the user finishes it or opens something else.
    private(set) var welcome: WelcomeStep?
    /// The Draw toolbar's second row, with the colours and thickness of the tool in use.
    private(set) var showsOptions = false
    /// Draw is in Mouse mode. There's no tool to show, so the notch looks normal.
    private(set) var usesMouse = false

    /// The tab with the green dot. Draw only gets it while a tool is in hand, not in Mouse mode.
    var dottedTab: PanelTab? { usesMouse ? nil : activeTab }

    /// In use, but shrunk to the small tab beside the notch.
    var isCollapsed: Bool { !isOpen && activeTab != nil && !usesMouse }
    var isHidden: Bool { !isOpen && !isCollapsed }
    /// Anything larger than the notch is showing: the tabs, the preview or the welcome.
    var isOpen: Bool { isExpanded || showsPreview || welcome != nil }

    mutating func hoverStarted() {
        guard !isOpen else { return }
        if let activeTab { tab = activeTab }
        isExpanded = true
    }

    mutating func hoverEnded() {
        guard !isHeldOpen, welcome == nil else { return }
        guard let activeTab, !usesMouse else { return leave() }
        tab = activeTab
    }

    mutating func select(_ newTab: PanelTab) {
        tab = newTab
    }

    /// Opens a tab by shortcut, without starting a feature.
    mutating func open(_ newTab: PanelTab) {
        tab = newTab
        isExpanded = true
        isHeldOpen = true
        showsPreview = false
        showsOptions = false
        welcome = nil
    }

    mutating func holdOpen() {
        if isExpanded { isHeldOpen = true }
    }

    /// Hides the panel. With a feature in use, the next hover opens that one.
    private mutating func leave() {
        if activeTab == nil { isExpanded = false } else { workBegan() }
    }

    /// Done with a quick task such as picking a clip: back to the feature in use, or hide.
    mutating func finishQuickTask() {
        guard let activeTab else { return close() }
        guard !usesMouse else { return leave() }
        tab = activeTab
        isHeldOpen = false
    }

    /// Starts using a feature, which pins the panel to it.
    mutating func start(_ feature: PanelTab) {
        activeTab = feature
        usesMouse = false
        tab = feature
        isExpanded = true
        showsPreview = false
        welcome = nil
    }

    mutating func useMouse(_ uses: Bool) {
        usesMouse = uses
    }

    mutating func showOptions(_ shows: Bool) {
        showsOptions = shows && isExpanded && tab == .draw
    }

    /// The user began working on screen (for example, drawing a stroke), so get out of the way.
    mutating func workBegan() {
        guard let activeTab else { return }
        tab = activeTab
        isExpanded = false
        isHeldOpen = false  // The second row comes back as it was left, so another pen is one click away.
    }

    /// Gets out of the way for a screenshot, without ending the feature in use.
    mutating func stepAside() {
        if let activeTab { tab = activeTab }
        isExpanded = false
        isHeldOpen = false
        showsPreview = false
        showsOptions = false
        welcome = nil
    }

    mutating func showPreview() {
        stepAside()
        showsPreview = true
    }

    mutating func hidePreview() {
        showsPreview = false
    }

    mutating func showWelcome(_ step: WelcomeStep = .point) {
        stepAside()
        welcome = step
    }

    /// Finishes the feature in use and hides the panel.
    mutating func close() {
        if activeTab != nil { tab = .capture }  // The next hover shows the menu, not the finished feature.
        activeTab = nil
        usesMouse = false
        showsOptions = false
        isExpanded = false
        isHeldOpen = false
        showsPreview = false
        welcome = nil
    }
}

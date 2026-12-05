import SwiftData
import WebKit
import Combine
import Services

@MainActor
protocol PageSelection {
    func didSelectPage(_ pageURL: URL)
}

protocol TabBarStore: Sendable {
    func getTabSessions() async -> [String: Data]?
    func saveTabSession(tabID: UUID, sessionData: Data) async
    func deleteTabSession(tabID: UUID) async

    func getTabListIDs() async -> [String]
    func saveTabListIDs(_ list: [String]) async

    func getSelectedTabID() async -> String?
    func saveSelectedTabID(_ tabID: String?) async
}

@MainActor
final class TabBarManager: ObservableObject {
    @Published private(set) var tabs: [TabComposer] = []
    @Published private(set) var selectedTab: TabComposer

    let windowViewModel: WindowViewModel

    let store: TabBarStore

    init(windowViewModel: WindowViewModel, store: TabBarStore) {
        self.windowViewModel = windowViewModel
        self.store = store

        let webKitWrapper = WebKitEngineWrapper()
        self.selectedTab = TabComposer(
            userActionDelegate: nil,
            webKitWrapper: webKitWrapper,
            windowViewModel: windowViewModel
        )

        windowViewModel.historyComposer.userActionDelegate = self
        windowViewModel.bookmarkComposer.viewModel.userActionDelegate = self
        windowViewModel.searchSuggestionComposer.userActionDelegate = self
    }

    func start() {
        Task {
            let tabListIDs = await store.getTabListIDs()
            if tabListIDs.isEmpty {
                createNewTab()
            } else {
                await fetchTabs(orderedIDs: tabListIDs)
            }
        }
    }

    func createNewTab() {
        let webKitWrapper = WebKitEngineWrapper()

        let composer = TabComposer(
            userActionDelegate: self,
            webKitWrapper: webKitWrapper,
            windowViewModel: windowViewModel
        )

        tabs.append(composer)
        selectedTab = composer
        saveLastSelectedTab(selectedTab.id.uuidString)

        if  let sessionData = composer.webKitWrapper.sessionData, composer.tabViewModel.showWebView == true {
            saveSession(tabID: composer.id, data: sessionData)
        }
    }

    func selectTab(at index: Int) {
        selectedTab = tabs[index]
        saveLastSelectedTab(selectedTab.id.uuidString)

        if let sessionData = selectedTab.webKitWrapper.sessionData {
            saveSession(tabID: selectedTab.id, data: sessionData)
        }
    }

    func closeTab(at index: Int) {
        let tabID = tabs[index].id

        if index == 0 && tabs.count == 1 {
            tabs.remove(at: 0)
            createNewTab()
            return
        }

        selectedTab = (index > 0) ? tabs[index - 1] : tabs[index + 1]

        saveLastSelectedTab(selectedTab.id.uuidString)
        tabs.remove(at: index)
        saveTabListOrder()
        deleteSession(tabID: tabID)
    }

    func closeAllTabs() {
        tabs.removeAll()
        createNewTab()
    }

    // MARK: Private

    private func fetchTabs(orderedIDs: [String]) async {
        guard let tabSessions = await store.getTabSessions() else { return }

        for tabID in orderedIDs {
            let webKitWrapper = WebKitEngineWrapper()

            if let sessionData = tabSessions[tabID] {
                webKitWrapper.sessionData = sessionData
            }

            let composer = TabComposer(
                tabID: UUID(uuidString: tabID),
                userActionDelegate: self,
                webKitWrapper: webKitWrapper,
                windowViewModel: windowViewModel
            )

            tabs.append(composer)
        }

        selectLastOpenedTab()
    }

    private func saveTabSessionData(tabID: UUID) {
        let tab = tabs.first(where: { $0.id == tabID })

        if let tab, let sessionData = tab.webKitWrapper.sessionData {
            saveSession(tabID: tab.id, data: sessionData)
        }
    }

    private func saveSession(tabID: UUID, data: Data) {
        Task {
            await store.saveTabSession(tabID: tabID, sessionData: data)
        }
    }

    private func deleteSession(tabID: UUID) {
        Task {
            await store.deleteTabSession(tabID: tabID)
        }
    }

    private func saveTabListOrder() {
        let tabListIDs = tabs.map { $0.id.uuidString }

        Task {
            await store.saveTabListIDs(tabListIDs)
        }
    }

    private func selectLastOpenedTab() {
        Task {
            if let lastIDString = await store.getSelectedTabID(),
               let lastID = UUID(uuidString: lastIDString),
               let foundTab = tabs.first(where: { $0.id == lastID }) {
                selectedTab = foundTab
            }
        }
    }

    private func saveLastSelectedTab(_ id: String) {
        Task {
            await store.saveSelectedTabID(id)
        }
    }
}

extension TabBarManager: TabUserActionDelegate {
    func didLoadPage(tabID: UUID) {
        saveTabSessionData(tabID: tabID)
        saveTabListOrder()
    }

    func didTapNewTab() {
        createNewTab()
    }
}

extension TabBarManager: PageSelection {
    func didSelectPage(_ pageURL: URL) {
        selectedTab.webKitWrapper.load(pageURL)
    }
}

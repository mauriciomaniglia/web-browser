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
final class TabBarManager<T: TabBarStore>: ObservableObject {
    @Published private(set) var tabs: [TabComposer] = []
    @Published private(set) var selectedTab: TabComposer

    let windowViewModel: WindowViewModel

    let tabBarStore: T

    init(windowViewModel: WindowViewModel, tabBarStore: T) {
        self.windowViewModel = windowViewModel
        self.tabBarStore = tabBarStore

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
            let tabListIDs = await tabBarStore.getTabListIDs()
            if tabListIDs.isEmpty {
                createNewTab()
            } else {
                fetchTabs(orderedIDs: tabListIDs)
            }
        }
    }

    func fetchTabs(orderedIDs: [String]) {
        Task {
            guard let tabSessions = await tabBarStore.getTabSessions() else { return }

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
            Task {
                await tabBarStore.saveTabSession(tabID: composer.id, sessionData: sessionData)
            }
        }
    }

    func saveTabSessionData(tabID: UUID) {
        let tab = tabs.first(where: { $0.id == tabID })

        if let tab, let sessionData = tab.webKitWrapper.sessionData {
            Task {
                await tabBarStore.saveTabSession(tabID: tab.id, sessionData: sessionData)
            }
        }
    }

    func selectTab(at index: Int) {
        selectedTab = tabs[index]
        saveLastSelectedTab(selectedTab.id.uuidString)

        if let sessionData = selectedTab.webKitWrapper.sessionData {
            Task {
                await tabBarStore.saveTabSession(tabID: selectedTab.id, sessionData: sessionData)
            }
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

        Task {
            await tabBarStore.deleteTabSession(tabID: tabID)
        }
    }

    func closeAllTabs() {
        tabs.removeAll()
        createNewTab()
    }

    private func saveTabListOrder() {
        let tabListIDs = tabs.map { $0.id.uuidString }

        Task {
            await tabBarStore.saveTabListIDs(tabListIDs)
        }
    }

    private func selectLastOpenedTab() {
        Task {
            if let lastIDString = await tabBarStore.getSelectedTabID(),
               let lastID = UUID(uuidString: lastIDString),
               let foundTab = tabs.first(where: { $0.id == lastID }) {
                selectedTab = foundTab
            }
        }
    }

    private func saveLastSelectedTab(_ id: String) {
        Task {
            await tabBarStore.saveSelectedTabID(id)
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

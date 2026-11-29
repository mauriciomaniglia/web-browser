import Foundation
import Services
import StorageServices

@MainActor
class BookmarkComposer {
    let store: BookmarkStoreAPI
    let viewModel: BookmarkViewModel
    let manager: BookmarkManager<BookmarkSwiftDataStore>

    var userActionDelegate: PageSelection?

    init(bookmarkStore: BookmarkSwiftDataStore) {
        self.store = bookmarkStore
        self.manager = BookmarkManager(bookmarkStore: bookmarkStore)
        self.viewModel = BookmarkViewModel(store: bookmarkStore, manager: manager)
    }
}

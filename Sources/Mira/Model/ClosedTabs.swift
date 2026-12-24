import AppKit

/// Kapatılan bir sekmenin geri getirilebilmesi için gerekenler: sırası, grubu ya da klasörü ve gezinme geçmişi.
/// Yalnızca bellekte durur; uygulama kapanınca arşivdeki adres ve başlık kalır.
struct ClosedTab {
    let id: UUID
    let url: URL
    let title: String
    let customTitle: String?
    let favicon: NSImage?
    let spaceID: UUID
    let index: Int
    let isPinned: Bool
    let isFavorite: Bool
    let pinnedURL: URL?
    let folderID: UUID?
    let groupID: UUID?
    /// Geri/ileri geçmişi ve kaydırma yeri.
    let state: Any?
}

/// Tek hareketle kapatılan sekmeler; ⇧⌘T ve bildirimdeki "Undo" hepsini birden geri getirir.
struct ClosedBatch: Identifiable {
    let id = UUID()
    var tabs: [ClosedTab]
    /// Sekmeleriyle birlikte silinmiş olabilecek gruplar ve listedeki yerleri.
    let groups: [(index: Int, group: TabGroup)]
    let split: SplitPair?
    /// Kapatılanlar arasında açık olan sekme varsa kimliği.
    let selectedID: UUID?
}

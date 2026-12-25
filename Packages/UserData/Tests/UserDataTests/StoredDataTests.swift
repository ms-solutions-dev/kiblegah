import Foundation
import SwiftData
import Testing

@testable import UserData

/// A store file as build 22 wrote it must open with every later version. If a model change breaks that, the
/// app would start with an empty transient store (`KiblegahApp.openStore`), and this is where it shows first.
///
/// New fields need a default value; after such a change the old file stays as it is. A new file only with
/// `KIBLEGAH_VERI=1 swift test --filter StoredDataTests`, under a new name next to the old one.
@MainActor @Suite struct StoredDataTests {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Veri")

    private func container(_ file: URL) throws -> ModelContainer {
        let schema = Schema(UserDataSchema.models)
        return try ModelContainer(
            for: schema, configurations: ModelConfiguration("Kiblegah", schema: schema, url: file))
    }

    @Test(arguments: ["bau22.store"]) func oldStoreOpensWithItsData(name: String) throws {
        let copy = FileManager.default.temporaryDirectory.appending(path: "store \(UUID()).store")
        try FileManager.default.copyItem(at: Self.folder.appending(path: name), to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let store = UserStore(container: try container(copy))
        #expect(store.note("a:2:255")?.metin == "Deneme notu")
        #expect(store.isSaved("a:94:5"))
        #expect(store.lastPosition() == "a:27:20")
        #expect(store.sessions().count == 1)
        // Every kind of record is there and readable.
        for model in UserDataSchema.models { try expectOne(model, in: store.container.mainContext) }
        store.saveNote("a:1:1", text: "Yeni")
        #expect(store.note("a:1:1")?.metin == "Yeni")
    }

    private func expectOne<M: PersistentModel>(_ model: M.Type, in context: ModelContext) throws {
        #expect(try context.fetchCount(FetchDescriptor<M>()) >= 1, "\(model)")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["KIBLEGAH_VERI"] == "1"))
    func writeStore() throws {
        let file = Self.folder.appending(path: "yeni.store")
        let store = UserStore(container: try container(file))
        store.saveNote("a:2:255", text: "Deneme notu")
        store.toggleSaved("a:94:5")
        store.saveLastPosition("a:27:20")
        store.addReading(firstIndex: 8, lastIndex: 27, seconds: 540, date: .now)
        store.addDhikr("serbest", 33, date: .now)
        store.addToMemorization("a:112:1-4")
        store.createCollection("Deneme")
        let c = store.container.mainContext
        c.insert(KoleksiyonOgesi(koleksiyon: "deneme", anahtar: "a:1:1"))
        c.insert(Hatim(ad: "Deneme"))
        c.insert(KiSohbeti(kimlik: "deneme"))
        c.insert(SoruCevabi(gun: "2026-12-25", secim: 1, dogru: true))
        c.insert(QuizTuru(gun: "2026-12-25", cesit: "gun", tohum: 1, alan: "", uzunluk: 10))
        c.insert(TekrarKarti(soru: "deneme"))
        c.insert(AlanSeviyesi(alan: "kuran"))
        c.insert(Duello(kod: "DENEME", alan: "kuran", uzunluk: 10))
        c.insert(
            KitapIsareti(kimlik: "deneme", kitap: "b", tur: "not", konum: "{}", metin: "m", anteil: 0.5))
        c.insert(KitapKonumu(kitap: "b", konum: "{}", anteil: 0.5))
        try c.save()
    }
}

import Browse
import Foundation
import Testing

struct FilterTests {
    private func photo(_ id: String, _ edit: (inout Photo) -> Void = { _ in }) -> Photo {
        var photo = Photo(id: id, name: id, fileName: id + ".PEF", captureDate: "2026-05-23 22:00:00")
        edit(&photo)
        return photo
    }

    private func ids(_ photos: [Photo], _ edit: (inout PhotoFilter) -> Void) -> [String] {
        var filter = PhotoFilter()
        edit(&filter)
        return filter.apply(to: photos).map(\.id)
    }

    @Test func ratingsAndRejection() {
        let photos = [photo("r") { $0.rating = -1 }, photo("0"), photo("3") { $0.rating = 3 }, photo("5") { $0.rating = 5 }]
        #expect(ids(photos) { _ in } == ["0", "3", "5"])
        #expect(ids(photos) { $0.includesRejected = true } == ["r", "0", "3", "5"])
        #expect(ids(photos) { $0.rating = .atLeast(4) } == ["5"])
        #expect(ids(photos) { $0.rating = .unrated } == ["0"])
        #expect(ids(photos) { $0.rating = .rejected } == ["r"])
    }

    @Test func criteriaCombine() {
        let photos = [
            photo("a") { $0.isFlagged = true; $0.colorLabel = .green; $0.keywords = ["mer"]; $0.lens = "70mm" },
            photo("b") { $0.isFlagged = true; $0.keywords = ["mer"]; $0.captureDate = "2018-05-02 10:00:00" },
            photo("c") { $0.colorLabel = .green; $0.camera = "K-5"; $0.captureDate = nil },
        ]
        #expect(ids(photos) { $0.isFlagged = true; $0.keyword = "mer" } == ["a", "b"])
        #expect(ids(photos) { $0.isFlagged = true; $0.period = "2026" } == ["a"])
        #expect(ids(photos) { $0.period = "2018-05" } == ["b"])
        #expect(ids(photos) { $0.label = .color(.green); $0.isFlagged = false } == ["c"])
        #expect(ids(photos) { $0.label = .unlabeled } == ["b"])
        #expect(ids(photos) { $0.camera = "K-5" } == ["c"])
        #expect(ids(photos) { $0.lens = "70mm" } == ["a"])
    }

    @Test func textIgnoresCaseAccentsAndOrder() {
        let photos = [photo("IMGP1") { $0.keywords = ["Église"]; $0.texts = ["Nuit d'été"] }, photo("IMGP2")]
        #expect(ids(photos) { $0.text = "ete EGLISE" } == ["IMGP1"])
        #expect(ids(photos) { $0.text = "imgp2.pef" } == ["IMGP2"])
        #expect(ids(photos) { $0.text = "église plage" } == [])
        #expect(ids(photos) { $0.text = "  " } == ["IMGP1", "IMGP2"])
    }

    @Test func activity() {
        var filter = PhotoFilter()
        filter.includesRejected = true
        filter.text = "  "
        #expect(!filter.isActive)
        filter.text = "a"
        #expect(filter.isActive)
    }

    @Test func choices() {
        let choices = FilterChoices([
            photo("a") { $0.keywords = ["mer", "Été"] }, photo("b") { $0.keywords = ["mer"]; $0.captureDate = "2026-04-01 0" },
            photo("c") { $0.captureDate = "2018-05-02 1" }, photo("d") { $0.captureDate = nil },
        ])
        #expect(choices.keywords == ["Été", "mer"])
        #expect(choices.periods == ["2026", "2026-05", "2026-04", "2018", "2018-05"])
    }

    @Test func fastEnough() {
        let photos = (0..<100_000).map { n in
            photo("IMGP\(n)") { $0.keywords = ["mer", "Été"]; $0.lens = "smc PENTAX-DA 70mm F2.4 Limited"; $0.camera = "PENTAX K-5" }
        }
        var filter = PhotoFilter()
        filter.text = "ete 99"
        let start = Date()
        #expect(!filter.apply(to: photos).isEmpty)
        print("MESURE recherche dans 100 000 photos : \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    }
}

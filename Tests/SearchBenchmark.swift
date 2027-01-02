import Foundation

#if !QINGGAI_TEST
    #error("Use -D QINGGAI_TEST for the in-memory record search benchmark")
#endif

// Both paths run the same search code. Only the lifetime of the prepared page differs.
// Timings include reading the visible records and preparing the search fields as needed.
// Data construction, validation and reporting are outside the timed sections.
@main @MainActor enum SearchBenchmark {
    static func measure(_ body: @MainActor () -> [SavedText]) -> (rows: [SavedText], ns: UInt64) {
        let start = DispatchTime.now().uptimeNanoseconds
        let rows = body()
        return (rows, DispatchTime.now().uptimeNanoseconds - start)
    }

    static func equal(_ a: [SavedText], _ b: [SavedText]) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).allSatisfy { x, y in
            x.id == y.id && x.when == y.when && x.expires == y.expires
                && x.kind.utf8.elementsEqual(y.kind.utf8)
                && x.draft.utf8.elementsEqual(y.draft.utf8)
                && x.text.utf8.elementsEqual(y.text.utf8)
        }
    }

    static func main() throws {
        let block = String(repeating: "中文 AｐＩ　１２３.４５ / 3,500。⚙️\n", count: 400)
        let rows = (0..<48).map { i in
            SavedText(
                text: block + "末尾编号\(i)号", draft: i.isMultiple(of: 2) ? "材料甲" : "材料乙",
                kind: i.isMultiple(of: 3) ? "访谈" : "手动保存")
        }
        let library = LibraryStore(), index = RecordSearch.Index()
        library.loadFixture(LocalLibrary(history: rows))
        let queries: [(String, [SavedText])] = [
            ("ａPi", rows), ("123.45", rows), ("材料乙", rows.filter { $0.draft == "材料乙" }),
            ("3，500", []), ("访谈", rows.filter { $0.kind == "访谈" }), ("编号４７号", [rows[47]]),
        ]
        var cached = [UInt64](), rebuilt = [UInt64]()
        for (i, sample) in queries.enumerated() {
            let (query, expected) = sample
            @MainActor func reuse() -> [SavedText] {
                index.page(in: library).filter(query: query, kind: nil)
            }
            @MainActor func rebuild() -> [SavedText] {
                RecordSearch.filter(RecordSearch.current(library), query: query, kind: nil)
            }
            // Alternate which implementation runs first. The first indexed search starts empty.
            let first = measure { i.isMultiple(of: 2) ? reuse() : rebuild() }
            let second = measure { i.isMultiple(of: 2) ? rebuild() : reuse() }
            let (hit, fresh) = i.isMultiple(of: 2) ? (first, second) : (second, first)
            guard equal(hit.rows, fresh.rows), equal(hit.rows, expected),
                index.page(in: library).prepared == rows.count
            else { fatalError("Mismatch at query \(i)") }
            cached.append(hit.ns); rebuilt.append(fresh.ns)
        }
        index.clear()
        for i in queries.indices {
            print(
                #"{"query":\#(i),"hits":\#(queries[i].1.count),"cached_ns":\#(cached[i]),"refold_ns":\#(rebuilt[i])}"#
            )
        }
        let units = rows.reduce(0) { $0 + $1.kind.utf16.count + $1.draft.utf16.count + $1.text.utf16.count }
        let summary: [String: UInt64] = [
            "rows": UInt64(rows.count), "utf16": UInt64(units), "verified": UInt64(queries.count),
            "cold_cached_ns": cached[0], "cold_refold_ns": rebuilt[0],
            "next5_cached_ns": cached.dropFirst().reduce(0, +),
            "next5_refold_ns": rebuilt.dropFirst().reduce(0, +),
            "next5_median_cached_ns": cached.dropFirst().sorted()[2],
            "next5_median_refold_ns": rebuilt.dropFirst().sorted()[2],
        ]
        print(String(decoding: try JSONEncoder().encode(summary), as: UTF8.self))
    }
}

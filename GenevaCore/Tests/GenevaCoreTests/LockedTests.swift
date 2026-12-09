import Testing
@testable import GenevaCore

@Suite struct LockedTests {
    @Test func everyChangeFromManyTasksIsCounted() async {
        let counter = Locked(0)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<64 {
                group.addTask {
                    for _ in 0..<500 { counter.withLock { $0 += 1 } }
                }
            }
        }
        #expect(counter.withLock { $0 } == 32_000)
    }

    @Test func aChangeAndItsResultComeFromOneHold() {
        let names = Locked<[String]>([])
        let count = names.withLock { list in
            list.append("Genesis")
            list.append("Exodus")
            return list.count
        }
        #expect(count == 2)
        #expect(names.withLock { $0 } == ["Genesis", "Exodus"])
    }
}

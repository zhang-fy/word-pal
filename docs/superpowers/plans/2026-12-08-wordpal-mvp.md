# 单词本（WordPal）MVP 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现 macOS 桌面单词本 MVP：快捷键存词（LLM 语境解析）→ FSRS 间隔重复 → 桌面伙伴 + 浮动面板提醒复习。

**Architecture:** 单 SPM 仓库：`WordKit` 共享核心库（模型 / FSRS 调度 / SQLite 存储 / LLM 客户端 / 宠物包）+ `WordPal` macOS 可执行目标（SwiftUI 菜单栏 App + AppKit 浮动面板）。`scripts/make-app.sh` 打包为 WordPal.app。

**Tech Stack:** Swift 6.4（Command Line Tools 即可，无需完整 Xcode）、SwiftUI + AppKit、swift-fsrs 6.x（FSRS 算法）、GRDB.swift 7.x（SQLite）、HotKey 0.2.x（全局快捷键）。

**规格文档:** `docs/superpowers/specs/2026-12-08-wordpal-design.md`
**交互参考:** `docs/mockups/wordpal-review-flow.html`

**环境说明:**
- 本机已验证：Swift 6.4.2（arm64），仅 Command Line Tools，`swift build / swift test` 可用。
- SPM 首次 resolve 依赖需要网络：在沙盒中执行构建命令会失败，需用 `require_escalated` 提权运行（ justification 写明"SPM 拉取依赖"）。
- 所有 `swift test` / `swift build` 命令工作目录均为仓库根 `/Users/zfy/codes/单词本`。


**环境修正（Task 1 执行期裁决，适用于全部后续任务）：**
- 本机 CLT 无 XCTest：所有测试改用 **swift-testing**。转换规则：`import XCTest` → `import Testing`；`final class XxxTests: XCTestCase` → `@Suite struct XxxTests`；`XCTAssertEqual(a,b)` → `#expect(a == b)`；`XCTAssertTrue/False(x)` → `#expect(x)` / `#expect(!x)`；`XCTAssertNil/NotNil` → `#expect(x == nil)` / `#expect(x != nil)`；`XCTAssertLessThan/GreaterThan` → `#expect(a < b)` / `#expect(a > b)`；`XCTAssertThrowsError(try expr) { error in ... }` → `#expect(throws: ...) { try expr }` 或 do/catch + `#expect`；`XCTFail(msg)` → `Issue.record(msg)`；`override func setUpWithError() throws` → `init() throws`；`override func tearDownWithError()` → `deinit`；测试方法加 `@Test`；async 测试直接 `@Test func x() async throws`。
- 测试命令统一为：`swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`（可加 --filter）。
- GRDB/SPM 缓存已就绪，后续任务不再全量下载。
- `.gitignore` 已含 `.build/ .superpowers/ build/`；`Package.resolved` 已提交。

**已核实的第三方 API（不要凭记忆改）：**
- swift-fsrs：`FSRS(parameters: FSRSParameters(requestRetention: 0.9))`；`FSRSDefaults().createEmptyCard()`；`try fsrs.next(card: card, now: now, grade: .good)` 返回含 `.card` / `.log`；`Rating`：`.again=1 / .hard=2 / .good=3 / .easy=4`；`CardState`（库导出，勿自定义同名）：`.new / .learning / .review / .relearning`；`Card` 是 Codable，字段含 `due / stability / difficulty / elapsedDays / scheduledDays / learningSteps / reps / lapses / state / lastReview`。
- GRDB：`DatabaseQueue(path:)`、`dbQueue.write { db in try db.execute(sql:arguments:) }`、`dbQueue.read { db in try Row.fetchAll(db, sql:arguments:) }`。
- HotKey：`HotKey(key: .w, modifiers: [.control, .option])`，`keyDownHandler` 回调。

---

## 文件结构

```
Package.swift                          SPM 声明（WordKit 库 + WordPal 可执行 + 测试）
Sources/WordKit/Models.swift           Word / WordStatus / CaptureCandidate / ReviewEntry
Sources/WordKit/Scheduler.swift        FSRS 封装 + 毕业 / leech 规则
Sources/WordKit/Store.swift            SQLite 持久化（word / card / review_log）
Sources/WordKit/LLMClient.swift        OpenAI 兼容客户端 + prompt + JSON 解析
Sources/WordKit/PetPack.swift          宠物包扫描 / 校验 / 帧提取
Tests/WordKitTests/ModelsTests.swift
Tests/WordKitTests/SchedulerTests.swift
Tests/WordKitTests/StoreTests.swift
Tests/WordKitTests/LLMClientTests.swift
Tests/WordKitTests/PetPackTests.swift
Sources/WordPal/WordPalApp.swift       @main，MenuBarExtra，AppState 装配
Sources/WordPal/AppState.swift         全局状态：store / 调度 / 设置 / 到期数
Sources/WordPal/Settings.swift         UserDefaults 设置封装
Sources/WordPal/HotKeyManager.swift    全局快捷键注册
Sources/WordPal/CapturePanel.swift     存词输入面板（NSPanel + SwiftUI）
Sources/WordPal/CaptureViewModel.swift 存词流程：LLM → 候选 → 入库
Sources/WordPal/SystemState.swift      全屏 / 专注检测
Sources/WordPal/ReminderScheduler.swift 60s 到期检查 + 三档模式 + 顺延
Sources/WordPal/ReviewPanel.swift      复习闪卡面板（不抢焦点）
Sources/WordPal/SpriteAnimator.swift   精灵图逐帧播放
Sources/WordPal/CompanionPanel.swift   伙伴浮动面板（拖拽 / 角标 / 点击）
Sources/WordPal/WordListView.swift     词库列表（归档 / 重置 / 删除）
Sources/WordPal/SettingsView.swift     设置（API / 快捷键 / 模式 / 上限 / 宠物）
scripts/make-app.sh                    打包 WordPal.app
scripts/Info.plist                     LSUIElement 菜单栏应用配置
```

---

### Task 1: SPM 骨架 + WordKit 模型

**Files:**
- Create: `Package.swift`
- Create: `Sources/WordKit/Models.swift`
- Test: `Tests/WordKitTests/ModelsTests.swift`

- [ ] **Step 1: 写失败的测试**

`Tests/WordKitTests/ModelsTests.swift`：

```swift
import XCTest
@testable import WordKit

final class ModelsTests: XCTestCase {
    func testNewWordDefaults() {
        let w = Word(term: "deprecated")
        XCTAssertEqual(w.term, "deprecated")
        XCTAssertEqual(w.status, .learning)
        XCTAssertEqual(w.leechCount, 0)
        XCTAssertFalse(w.needsDefinition)
        XCTAssertEqual(w.sentence, "")
    }

    func testCandidateDecoding() throws {
        let json = """
        {"term":"identity","phonetic":"/aɪˈdentəti/","pos":"n.","contextMeaning":"身份；标识","generalMeaning":"身份"}
        """.data(using: .utf8)!
        let c = try JSONDecoder().decode(CaptureCandidate.self, from: json)
        XCTAssertEqual(c.term, "identity")
        XCTAssertEqual(c.pos, "n.")
        XCTAssertEqual(c.id, "identity")
    }

    func testWordStatusRawValues() {
        XCTAssertEqual(WordStatus.learning.rawValue, "learning")
        XCTAssertEqual(WordStatus.graduated.rawValue, "graduated")
        XCTAssertEqual(WordStatus.archived.rawValue, "archived")
    }
}
```

- [ ] **Step 2: 建 Package.swift 并跑测试确认失败**

`Package.swift`：

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WordPal",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WordKit", targets: ["WordKit"]),
        .executable(name: "WordPal", targets: ["WordPal"]),
    ],
    dependencies: [
        .package(url: "https://github.com/open-spaced-repetition/swift-fsrs", from: "6.0.0"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
        .package(url: "https://github.com/soffes/HotKey", from: "0.2.0"),
    ],
    targets: [
        .target(name: "WordKit", dependencies: [
            .product(name: "FSRS", package: "swift-fsrs"),
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
        .executableTarget(name: "WordPal", dependencies: [
            "WordKit",
            .product(name: "HotKey", package: "HotKey"),
        ]),
        .testTarget(name: "WordKitTests", dependencies: ["WordKit"]),
    ]
)
```

先建空目录占位：`mkdir -p Sources/WordKit Sources/WordPal Tests/WordKitTests`，并写 `Sources/WordPal/main.swift` 临时内容 `print("WordPal")`（后续 Task 6 替换）。

Run: `swift test`（首次需提权拉依赖）
Expected: 编译失败，`cannot find 'Word' in scope`

- [ ] **Step 3: 实现模型**

`Sources/WordKit/Models.swift`：

```swift
import Foundation

public enum WordStatus: String, Codable, Sendable {
    case learning, graduated, archived
}

public struct Word: Identifiable, Codable, Sendable {
    public var id: Int64
    public var term: String
    public var phonetic: String
    public var pos: String
    public var contextMeaning: String
    public var generalMeaning: String
    public var sentence: String
    public var source: String
    public var status: WordStatus
    public var leechCount: Int
    public var createdAt: Date
    public var needsDefinition: Bool

    public init(
        id: Int64 = 0, term: String, phonetic: String = "", pos: String = "",
        contextMeaning: String = "", generalMeaning: String = "", sentence: String = "",
        source: String = "", status: WordStatus = .learning, leechCount: Int = 0,
        createdAt: Date = Date(), needsDefinition: Bool = false
    ) {
        self.id = id; self.term = term; self.phonetic = phonetic; self.pos = pos
        self.contextMeaning = contextMeaning; self.generalMeaning = generalMeaning
        self.sentence = sentence; self.source = source; self.status = status
        self.leechCount = leechCount; self.createdAt = createdAt
        self.needsDefinition = needsDefinition
    }
}

public struct CaptureCandidate: Identifiable, Codable, Sendable {
    public var id: String { term }
    public var term: String
    public var phonetic: String
    public var pos: String
    public var contextMeaning: String
    public var generalMeaning: String

    public init(term: String, phonetic: String = "", pos: String = "",
                contextMeaning: String = "", generalMeaning: String = "") {
        self.term = term; self.phonetic = phonetic; self.pos = pos
        self.contextMeaning = contextMeaning; self.generalMeaning = generalMeaning
    }
}

public struct ReviewEntry: Codable, Sendable {
    public var wordId: Int64
    public var rating: Int
    public var reviewedAt: Date
    public var scheduledDays: Double

    public init(wordId: Int64, rating: Int, reviewedAt: Date, scheduledDays: Double) {
        self.wordId = wordId; self.rating = rating
        self.reviewedAt = reviewedAt; self.scheduledDays = scheduledDays
    }
}
```

- [ ] **Step 4: 跑测试确认通过**

Run: `swift test`
Expected: `ModelsTests` 3 个测试 PASS

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources Tests
git commit -m "feat: SPM 骨架与 WordKit 数据模型"
```

---

### Task 2: Scheduler（FSRS 封装 + 毕业 / leech 规则）

**Files:**
- Create: `Sources/WordKit/Scheduler.swift`
- Test: `Tests/WordKitTests/SchedulerTests.swift`

- [ ] **Step 1: 写失败的测试**

```swift
import XCTest
import FSRS
@testable import WordKit

final class SchedulerTests: XCTestCase {
    let scheduler = Scheduler(retention: 0.9)
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAgainSchedulesSoonerThanGood() throws {
        let card = scheduler.newCard()
        let again = try scheduler.review(wordId: 1, card: card, rating: 1, recentRatings: [], now: now)
        let good = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: [], now: now)
        XCTAssertLessThan(again.card.due, good.card.due)
        XCTAssertEqual(again.entry.rating, 1)
        XCTAssertEqual(again.card.lapses, 1)
    }

    func testGoodExtendsIntervalOverReps() throws {
        var card = scheduler.newCard()
        var due = now
        var lastInterval = 0.0
        for i in 0..<5 {
            let r = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: Array(repeating: 3, count: i), now: due)
            card = r.card
            due = card.due
            if i >= 2 { XCTAssertGreaterThan(card.scheduledDays, lastInterval) }
            lastInterval = card.scheduledDays
        }
    }

    func testGraduationRequires21DaysAndThreeGoods() throws {
        var card = scheduler.newCard()
        card.state = .review
        card.scheduledDays = 30
        card.stability = 30
        card.reps = 10
        let r = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: [3, 3], now: now)
        XCTAssertEqual(r.status, .graduated)
        let r2 = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: [1, 3], now: now)
        XCTAssertEqual(r2.status, .learning)
    }

    func testLeechAtFourLapses() throws {
        var card = scheduler.newCard()
        card.lapses = 3
        let r = try scheduler.review(wordId: 1, card: card, rating: 1, recentRatings: [], now: now)
        XCTAssertTrue(r.isLeech)
        XCTAssertEqual(r.card.lapses, 4)
    }
}
```

- [ ] **Step 2: 跑测试确认失败**

Run: `swift test --filter SchedulerTests`
Expected: 编译失败 `cannot find 'Scheduler' in scope`

- [ ] **Step 3: 实现 Scheduler**

```swift
import Foundation
import FSRS

public struct Scheduler: Sendable {
    private let fsrs: FSRS

    public init(retention: Double = 0.9) {
        self.fsrs = FSRS(parameters: FSRSParameters(requestRetention: retention))
    }

    public func newCard() -> Card {
        FSRSDefaults().createEmptyCard()
    }

    public struct Outcome: Sendable {
        public let card: Card
        public let entry: ReviewEntry
        public let status: WordStatus
        public let isLeech: Bool
    }

    public func review(
        wordId: Int64, card: Card, rating: Int,
        recentRatings: [Int], now: Date = Date()
    ) throws -> Outcome {
        let grade: Rating = switch rating {
        case 1: .again
        case 2: .hard
        default: .good
        }
        let result = try fsrs.next(card: card, now: now, grade: grade)
        let updated = result.card
        let lastThree = (recentRatings + [rating]).suffix(3)
        let graduated = updated.state == .review
            && updated.scheduledDays >= 21
            && lastThree.count == 3 && lastThree.allSatisfy { $0 == 3 }
        let entry = ReviewEntry(
            wordId: wordId, rating: rating, reviewedAt: now,
            scheduledDays: updated.scheduledDays
        )
        return Outcome(
            card: updated, entry: entry,
            status: graduated ? .graduated : .learning,
            isLeech: updated.lapses >= 4
        )
    }
}
```

- [ ] **Step 4: 跑测试确认通过**

Run: `swift test --filter SchedulerTests`
Expected: 4 个测试 PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/WordKit/Scheduler.swift Tests/WordKitTests/SchedulerTests.swift
git commit -m "feat: FSRS 调度封装与毕业/leech 规则"
```

---

### Task 3: Store（SQLite 持久化）

**Files:**
- Create: `Sources/WordKit/Store.swift`
- Test: `Tests/WordKitTests/StoreTests.swift`

- [ ] **Step 1: 写失败的测试**

```swift
import XCTest
import FSRS
@testable import WordKit

final class StoreTests: XCTestCase {
    var store: Store!
    let scheduler = Scheduler()

    override func setUpWithError() throws {
        store = try Store(path: ":memory:")
    }

    func testInsertAndFetchByTerm() throws {
        let id = try store.insertWord(Word(term: "deprecated", sentence: "This package has been deprecated."), card: scheduler.newCard())
        let found = try store.word(forTerm: "deprecated")
        XCTAssertEqual(found?.id, id)
        XCTAssertEqual(found?.sentence, "This package has been deprecated.")
        XCTAssertNil(try store.word(forTerm: "missing"))
    }

    func testDueWordsRespectsStatusAndTime() throws {
        let now = Date()
        var card = scheduler.newCard()
        card.due = now.addingTimeInterval(-60)
        let id = try store.insertWord(Word(term: "due"), card: card)
        var future = scheduler.newCard()
        future.due = now.addingTimeInterval(3600)
        _ = try store.insertWord(Word(term: "future"), card: future)
        let due = try store.dueWords(now: now, limit: 5)
        XCTAssertEqual(due.map { $0.0.term }, ["due"])
        try store.setStatus(wordId: id, status: .graduated)
        XCTAssertTrue(try store.dueWords(now: now, limit: 5).isEmpty)
    }

    func testSaveReviewPersistsCardAndLog() throws {
        let now = Date()
        let id = try store.insertWord(Word(term: "identity"), card: scheduler.newCard())
        let r = try scheduler.review(wordId: id, card: scheduler.newCard(), rating: 3, recentRatings: [], now: now)
        try store.saveReview(wordId: id, card: r.card, entry: r.entry, status: r.status, leechCount: r.card.lapses)
        let ratings = try store.recentRatings(wordId: id, limit: 5)
        XCTAssertEqual(ratings, [3])
        let due = try store.dueWords(now: now.addingTimeInterval(86400 * 400), limit: 5)
        XCTAssertEqual(due.count, 1)
    }

    func testNewWordsToday() throws {
        let now = Date()
        _ = try store.insertWord(Word(term: "a", createdAt: now), card: scheduler.newCard())
        _ = try store.insertWord(Word(term: "b", createdAt: now.addingTimeInterval(-86400 * 2)), card: scheduler.newCard())
        XCTAssertEqual(try store.newWordsToday(now: now), 1)
    }

    func testPendingDefinitions() throws {
        let id = try store.insertWord(Word(term: "offline", needsDefinition: true), card: scheduler.newCard())
        XCTAssertEqual(try store.pendingDefinitions().map { $0.term }, ["offline"])
        try store.updateDefinition(wordId: id, phonetic: "/x/", pos: "n.", contextMeaning: "离线", generalMeaning: "离线")
        XCTAssertTrue(try store.pendingDefinitions().isEmpty)
        XCTAssertEqual(try store.word(forTerm: "offline")?.needsDefinition, false)
    }

    func testResetProgress() throws {
        let id = try store.insertWord(Word(term: "reset"), card: scheduler.newCard())
        try store.setStatus(wordId: id, status: .graduated)
        try store.resetProgress(wordId: id, card: scheduler.newCard())
        let w = try store.word(forTerm: "reset")
        XCTAssertEqual(w?.status, .learning)
        XCTAssertEqual(w?.leechCount, 0)
    }
}
```

- [ ] **Step 2: 跑测试确认失败**

Run: `swift test --filter StoreTests`
Expected: 编译失败 `cannot find 'Store' in scope`

- [ ] **Step 3: 实现 Store**

```swift
import Foundation
import GRDB
import FSRS

public final class Store: @unchecked Sendable {
    private let dbQueue: DatabaseQueue

    public init(path: String) throws {
        dbQueue = try DatabaseQueue(path: path)
        try dbQueue.write { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS word (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    term TEXT NOT NULL UNIQUE,
                    phonetic TEXT NOT NULL DEFAULT '',
                    pos TEXT NOT NULL DEFAULT '',
                    contextMeaning TEXT NOT NULL DEFAULT '',
                    generalMeaning TEXT NOT NULL DEFAULT '',
                    sentence TEXT NOT NULL DEFAULT '',
                    source TEXT NOT NULL DEFAULT '',
                    status TEXT NOT NULL DEFAULT 'learning',
                    leechCount INTEGER NOT NULL DEFAULT 0,
                    createdAt REAL NOT NULL,
                    needsDefinition INTEGER NOT NULL DEFAULT 0
                )
                """)
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS card (
                    wordId INTEGER PRIMARY KEY REFERENCES word(id) ON DELETE CASCADE,
                    json TEXT NOT NULL,
                    dueAt REAL NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS review_log (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    wordId INTEGER NOT NULL REFERENCES word(id) ON DELETE CASCADE,
                    rating INTEGER NOT NULL,
                    reviewedAt REAL NOT NULL,
                    scheduledDays REAL NOT NULL
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS idx_card_due ON card(dueAt)")
        }
    }

    private static func word(from row: Row) -> Word {
        Word(
            id: row["id"], term: row["term"], phonetic: row["phonetic"], pos: row["pos"],
            contextMeaning: row["contextMeaning"], generalMeaning: row["generalMeaning"],
            sentence: row["sentence"], source: row["source"],
            status: WordStatus(rawValue: row["status"]) ?? .learning,
            leechCount: row["leechCount"],
            createdAt: Date(timeIntervalSince1970: row["createdAt"]),
            needsDefinition: (row["needsDefinition"] as Int64) != 0
        )
    }

    private static func card(fromJSON json: String) throws -> Card {
        try JSONDecoder().decode(Card.self, from: Data(json.utf8))
    }

    public func insertWord(_ word: Word, card: Card) throws -> Int64 {
        let json = String(data: try JSONEncoder().encode(card), encoding: .utf8)!
        return try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO word (term, phonetic, pos, contextMeaning, generalMeaning, sentence, source, status, leechCount, createdAt, needsDefinition)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [
                    word.term, word.phonetic, word.pos, word.contextMeaning, word.generalMeaning,
                    word.sentence, word.source, word.status.rawValue, word.leechCount,
                    word.createdAt.timeIntervalSince1970, word.needsDefinition ? 1 : 0,
                ])
            let id = db.lastInsertedRowID
            try db.execute(sql: "INSERT INTO card (wordId, json, dueAt) VALUES (?, ?, ?)",
                           arguments: [id, json, card.due.timeIntervalSince1970])
            return id
        }
    }

    public func word(forTerm term: String) throws -> Word? {
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM word WHERE term = ?", arguments: [term]).map(Self.word)
        }
    }

    public func word(id: Int64) throws -> Word? {
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM word WHERE id = ?", arguments: [id]).map(Self.word)
        }
    }

    public func dueWords(now: Date, limit: Int) throws -> [(Word, Card)] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT word.*, card.json AS cardJson FROM word
                JOIN card ON card.wordId = word.id
                WHERE word.status = 'learning' AND card.dueAt <= ?
                ORDER BY card.dueAt ASC LIMIT ?
                """, arguments: [now.timeIntervalSince1970, limit])
            return try rows.map { (Self.word(from: $0), try Self.card(fromJSON: $0["cardJson"])) }
        }
    }

    public func saveReview(wordId: Int64, card: Card, entry: ReviewEntry, status: WordStatus, leechCount: Int) throws {
        let json = String(data: try JSONEncoder().encode(card), encoding: .utf8)!
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE card SET json = ?, dueAt = ? WHERE wordId = ?",
                           arguments: [json, card.due.timeIntervalSince1970, wordId])
            try db.execute(sql: "INSERT INTO review_log (wordId, rating, reviewedAt, scheduledDays) VALUES (?, ?, ?, ?)",
                           arguments: [wordId, entry.rating, entry.reviewedAt.timeIntervalSince1970, entry.scheduledDays])
            try db.execute(sql: "UPDATE word SET status = ?, leechCount = ? WHERE id = ?",
                           arguments: [status.rawValue, leechCount, wordId])
        }
    }

    /// 返回最近 limit 条评分，按时间【从旧到新】排列（Scheduler 的 recentRatings 约定）。
    public func recentRatings(wordId: Int64, limit: Int) throws -> [Int] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT rating FROM review_log WHERE wordId = ? ORDER BY reviewedAt DESC LIMIT ?
                """, arguments: [wordId, limit])
            return rows.map { (row: Row) -> Int in row["rating"] }.reversed()
        }
    }

    public func newWordsToday(now: Date) throws -> Int {
        let start = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        return try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM word WHERE createdAt >= ?", arguments: [start]) ?? 0
        }
    }

    public func allWords() throws -> [Word] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM word ORDER BY createdAt DESC").map(Self.word)
        }
    }

    public func setStatus(wordId: Int64, status: WordStatus) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE word SET status = ? WHERE id = ?", arguments: [status.rawValue, wordId])
        }
    }

    public func resetProgress(wordId: Int64, card: Card) throws {
        let json = String(data: try JSONEncoder().encode(card), encoding: .utf8)!
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE card SET json = ?, dueAt = ? WHERE wordId = ?",
                           arguments: [json, card.due.timeIntervalSince1970, wordId])
            try db.execute(sql: "UPDATE word SET status = 'learning', leechCount = 0 WHERE id = ?", arguments: [wordId])
        }
    }

    public func deleteWord(wordId: Int64) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM word WHERE id = ?", arguments: [wordId])
        }
    }

    public func pendingDefinitions() throws -> [Word] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM word WHERE needsDefinition = 1").map(Self.word)
        }
    }

    public func updateDefinition(wordId: Int64, phonetic: String, pos: String, contextMeaning: String, generalMeaning: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                UPDATE word SET phonetic = ?, pos = ?, contextMeaning = ?, generalMeaning = ?, needsDefinition = 0 WHERE id = ?
                """, arguments: [phonetic, pos, contextMeaning, generalMeaning, wordId])
        }
    }
}
```

注意：`word(from:)` 里 GRDB Row 的下标返回类型由上下文推断（`id: Int64`、`term: String` 等），若编译器报类型推断错误，给对应列加显式类型标注，如 `let id: Int64 = row["id"]`。

- [ ] **Step 4: 跑测试确认通过**

Run: `swift test --filter StoreTests`
Expected: 6 个测试 PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/WordKit/Store.swift Tests/WordKitTests/StoreTests.swift
git commit -m "feat: SQLite 存储（词/卡/复习日志/到期查询）"
```

---

### Task 4: LLMClient（OpenAI 兼容 + 语境提取）

**Files:**
- Create: `Sources/WordKit/LLMClient.swift`
- Test: `Tests/WordKitTests/LLMClientTests.swift`

- [ ] **Step 1: 写失败的测试**

```swift
import XCTest
@testable import WordKit

final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (response, data) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}

final class LLMClientTests: XCTestCase {
    var client: LLMClient!

    override func setUp() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        client = LLMClient(
            config: LLMConfig(baseURL: "https://api.example.com/v1", apiKey: "sk-test", model: "test-model"),
            session: URLSession(configuration: config)
        )
    }

    private func mockResponse(content: String, status: Int = 200) {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
            let body = """
            {"choices":[{"message":{"content":\(String(data: try! JSONEncoder().encode(content), encoding: .utf8)!)}}]}
            """
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
    }

    func testExtractFromSentence() async throws {
        mockResponse(content: #"{"words":[{"term":"deprecated","phonetic":"/ˈdeprəkeɪtɪd/","pos":"adj.","contextMeaning":"弃用的","generalMeaning":"不推荐"}]}"#)
        let candidates = try await client.extract(fromSentence: "This package has been deprecated.")
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0].term, "deprecated")
        XCTAssertEqual(candidates[0].contextMeaning, "弃用的")
    }

    func testStripsCodeFences() async throws {
        mockResponse(content: "```json\n{\"words\":[{\"term\":\"identity\",\"phonetic\":\"\",\"pos\":\"n.\",\"contextMeaning\":\"身份\",\"generalMeaning\":\"身份\"}]}\n```")
        let candidates = try await client.extract(fromSentence: "new identity packages")
        XCTAssertEqual(candidates[0].term, "identity")
    }

    func testDefineSingleWord() async throws {
        mockResponse(content: #"{"words":[{"term":"concise","phonetic":"/kənˈsaɪs/","pos":"adj.","contextMeaning":"简洁的","generalMeaning":"简洁的"}]}"#)
        let c = try await client.define(term: "concise")
        XCTAssertEqual(c.term, "concise")
    }

    func testHTTPErrorThrows() async {
        mockResponse(content: "{}", status: 401)
        do {
            _ = try await client.define(term: "x")
            XCTFail("should throw")
        } catch let LLMError.http(code) {
            XCTAssertEqual(code, 401)
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testNotConfiguredThrows() async {
        let empty = LLMClient(config: LLMConfig(baseURL: "", apiKey: "", model: ""))
        do {
            _ = try await empty.define(term: "x")
            XCTFail("should throw")
        } catch LLMError.notConfigured {} catch {
            XCTFail("wrong error: \(error)")
        }
    }
}
```

- [ ] **Step 2: 跑测试确认失败**

Run: `swift test --filter LLMClientTests`
Expected: 编译失败 `cannot find 'LLMClient' in scope`

- [ ] **Step 3: 实现 LLMClient**

```swift
import Foundation

public struct LLMConfig: Codable, Sendable {
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.model = model
    }
    public var isConfigured: Bool { !baseURL.isEmpty && !apiKey.isEmpty && !model.isEmpty }
}

public enum LLMError: Error, Equatable {
    case notConfigured, badResponse, http(Int), emptyContent
}

public struct LLMClient: Sendable {
    private let config: LLMConfig
    private let session: URLSession

    public init(config: LLMConfig, session: URLSession = .shared) {
        self.config = config; self.session = session
    }

    private static let sentenceSystemPrompt = """
    你是英语学习助手。从用户给的英文句子中挑出偏难的词（CEFR B2 以上或低频词），最多 6 个，按句中顺序。只输出 JSON，不要输出任何其他文字：
    {"words":[{"term":"原形单词","phonetic":"音标","pos":"词性缩写如 n./v./adj.","contextMeaning":"该词在这句中的中文释义","generalMeaning":"通用中文释义"}]}
    """

    private static let wordSystemPrompt = """
    你是英语学习助手。给出用户所查英文单词的音标、词性、中文释义。只输出 JSON，不要输出任何其他文字：
    {"words":[{"term":"原形单词","phonetic":"音标","pos":"词性缩写","contextMeaning":"中文释义","generalMeaning":"通用中文释义"}]}
    """

    public func extract(fromSentence sentence: String) async throws -> [CaptureCandidate] {
        try await chat(system: Self.sentenceSystemPrompt, user: sentence)
    }

    public func define(term: String) async throws -> CaptureCandidate {
        let words = try await chat(system: Self.wordSystemPrompt, user: term)
        guard let first = words.first else { throw LLMError.emptyContent }
        return first
    }

    public func testConnection() async throws -> Bool {
        _ = try await chat(system: "只输出 JSON：{\"words\":[]}", user: "ping")
        return true
    }

    private func chat(system: String, user: String) async throws -> [CaptureCandidate] {
        guard config.isConfigured else { throw LLMError.notConfigured }
        let base = config.baseURL.hasSuffix("/") ? String(config.baseURL.dropLast()) : config.baseURL
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        let body: [String: Any] = [
            "model": config.model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LLMError.badResponse }
        guard http.statusCode == 200 else { throw LLMError.http(http.statusCode) }
        guard
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = obj["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else { throw LLMError.badResponse }
        return try Self.parseCandidates(content)
    }

    static func parseCandidates(_ content: String) throws -> [CaptureCandidate] {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "```json", with: "")
            text = text.replacingOccurrences(of: "```", with: "")
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else {
            throw LLMError.badResponse
        }
        let json = String(text[start...end])
        struct Envelope: Decodable { let words: [CaptureCandidate] }
        return try JSONDecoder().decode(Envelope.self, from: Data(json.utf8)).words
    }
}
```

- [ ] **Step 4: 跑测试确认通过**

Run: `swift test --filter LLMClientTests`
Expected: 5 个测试 PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/WordKit/LLMClient.swift Tests/WordKitTests/LLMClientTests.swift
git commit -m "feat: OpenAI 兼容 LLM 客户端与整句生词提取"
```

---

### Task 5: PetPack（宠物包扫描 / 校验 / 帧提取）

**Files:**
- Create: `Sources/WordKit/PetPack.swift`
- Test: `Tests/WordKitTests/PetPackTests.swift`

- [ ] **Step 1: 写失败的测试**

测试用 CGContext 程序化生成精灵图（不依赖外部素材）：

```swift
import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import WordKit

final class PetPackTests: XCTestCase {
    var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    /// 生成 w×h 精灵图；filledRows 里的行画不透明色块，其余全透明。
    private func makeSheet(width: Int, height: Int, filledRows: [Int]) throws -> URL {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for row in filledRows {
            ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            // CGContext 原点在左下，行号从上往下换算
            ctx.fill(CGRect(x: 0, y: height - (row + 1) * 208, width: width, height: 208))
        }
        let image = ctx.makeImage()!
        let url = tmp.appendingPathComponent("spritesheet.png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func makePack(id: String, sheet: URL) throws -> URL {
        let dir = tmp.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let manifest = """
        {"id":"\(id)","displayName":"Test Pet","description":"test","spritesheetPath":"spritesheet.png"}
        """
        try manifest.write(to: dir.appendingPathComponent("pet.json"), atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(at: sheet, to: dir.appendingPathComponent("spritesheet.png"))
        return dir
    }

    func testScanValidV1Pack() throws {
        let sheet = try makeSheet(width: 1536, height: 1872, filledRows: [0, 3, 4])
        _ = try makePack(id: "test-pet", sheet: sheet)
        let packs = PetLibrary(directory: tmp).scan()
        XCTAssertEqual(packs.count, 1)
        XCTAssertEqual(packs[0].displayName, "Test Pet")
        XCTAssertEqual(packs[0].layout, .v1)
    }

    func testRejectsWrongSize() throws {
        let sheet = try makeSheet(width: 1000, height: 1000, filledRows: [0])
        let dir = try makePack(id: "bad-size", sheet: sheet)
        XCTAssertThrowsError(try PetLibrary(directory: tmp).validate(directory: dir)) { error in
            guard case PetPackError.badImageSize = error else { return XCTFail("wrong: \(error)") }
        }
    }

    func testRejectsMissingManifest() throws {
        let dir = tmp.appendingPathComponent("no-manifest")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        XCTAssertThrowsError(try PetLibrary(directory: tmp).validate(directory: dir)) { error in
            XCTAssertEqual(error as? PetPackError, .missingManifest)
        }
    }

    func testFrameCountsAndIdleFallback() throws {
        let sheet = try makeSheet(width: 1536, height: 1872, filledRows: [0])
        let dir = try makePack(id: "idle-only", sheet: sheet)
        let pack = try PetLibrary(directory: tmp).validate(directory: dir)
        let lib = PetLibrary(directory: tmp)
        XCTAssertEqual(try lib.frames(pack: pack, state: .idle).count, 6)
        // waving 行全透明 → 回退 idle 的 6 帧
        XCTAssertEqual(try lib.frames(pack: pack, state: .waving).count, 6)
    }

    func testV2LayoutDetected() throws {
        let sheet = try makeSheet(width: 1536, height: 2288, filledRows: [0])
        let dir = try makePack(id: "v2-pet", sheet: sheet)
        let pack = try PetLibrary(directory: tmp).validate(directory: dir)
        XCTAssertEqual(pack.layout, .v2)
    }
}
```

- [ ] **Step 2: 跑测试确认失败**

Run: `swift test --filter PetPackTests`
Expected: 编译失败 `cannot find 'PetLibrary' in scope`

- [ ] **Step 3: 实现 PetPack**

```swift
import Foundation
import CoreGraphics
import ImageIO

public enum PetLayout: String, Sendable {
    case v1, v2
}

public enum PetState: Int, CaseIterable, Sendable {
    case idle = 0, runningRight, runningLeft, waving, jumping, failed, waiting, running, review

    /// 每行帧数（v1/v2 的 0-8 行一致）
    public var frameCount: Int {
        switch self {
        case .idle: 6
        case .runningRight, .runningLeft, .failed: 8
        case .waving: 4
        case .jumping: 5
        case .waiting, .running, .review: 6
        }
    }
}

public struct PetPack: Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let description: String
    public let directory: URL
    public let sheetURL: URL
    public let layout: PetLayout
}

public enum PetPackError: Error, Equatable {
    case missingManifest, badManifest, missingSheet, badImageSize(Int, Int), noAlpha, emptyIdleRow
}

public struct PetLibrary: Sendable {
    public let directory: URL
    public static let cellWidth = 192
    public static let cellHeight = 208

    public init(directory: URL) {
        self.directory = directory
    }

    public func scan() -> [PetPack] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return dirs.compactMap { try? validate(directory: $0) }
    }

    public func validate(directory packDir: URL) throws -> PetPack {
        let manifestURL = packDir.appendingPathComponent("pet.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else { throw PetPackError.missingManifest }
        struct Manifest: Decodable {
            let id: String, displayName: String, description: String?, spritesheetPath: String
        }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL)) else {
            throw PetPackError.badManifest
        }
        let sheetURL = packDir.appendingPathComponent(manifest.spritesheetPath)
        guard FileManager.default.fileExists(atPath: sheetURL.path) else { throw PetPackError.missingSheet }
        guard let source = CGImageSourceCreateWithURL(sheetURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PetPackError.missingSheet }
        let layout: PetLayout
        switch (image.width, image.height) {
        case (1536, 1872): layout = .v1
        case (1536, 2288): layout = .v2
        default: throw PetPackError.badImageSize(image.width, image.height)
        }
        guard image.alphaInfo != .none else { throw PetPackError.noAlpha }
        // idle 行（第 0 行）6 格必须非全透明
        for col in 0..<PetState.idle.frameCount where Self.isCellEmpty(image, row: 0, col: col) {
            throw PetPackError.emptyIdleRow
        }
        return PetPack(id: manifest.id, displayName: manifest.displayName,
                       description: manifest.description ?? "", directory: packDir,
                       sheetURL: sheetURL, layout: layout)
    }

    public func frames(pack: PetPack, state: PetState) throws -> [CGImage] {
        guard let source = CGImageSourceCreateWithURL(pack.sheetURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PetPackError.missingSheet }
        let effective: PetState = Self.isCellEmpty(image, row: state.rawValue, col: 0) ? .idle : state
        return (0..<effective.frameCount).compactMap { col in
            image.cropping(to: CGRect(x: col * Self.cellWidth, y: effective.rawValue * Self.cellHeight,
                                      width: Self.cellWidth, height: Self.cellHeight))
        }
    }

    /// 把格子缩绘到 1×1 像素，平均 alpha 为 0 视为空格。
    static func isCellEmpty(_ image: CGImage, row: Int, col: Int) -> Bool {
        guard let cell = image.cropping(to: CGRect(x: col * cellWidth, y: row * cellHeight,
                                                   width: cellWidth, height: cellHeight)) else { return true }
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.interpolationQuality = .medium
        ctx.draw(cell, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[3] == 0
    }
}
```

- [ ] **Step 4: 跑测试确认通过**

Run: `swift test --filter PetPackTests`
Expected: 5 个测试 PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/WordKit/PetPack.swift Tests/WordKitTests/PetPackTests.swift
git commit -m "feat: 宠物包扫描/校验/帧提取（兼容 v1/v2 精灵图）"
```

---

### Task 6: App 骨架 + 菜单栏 + 打包脚本

**Files:**
- Create: `Sources/WordPal/WordPalApp.swift`
- Create: `Sources/WordPal/AppState.swift`
- Create: `Sources/WordPal/Settings.swift`
- Create: `scripts/make-app.sh`
- Create: `scripts/Info.plist`
- Delete: `Sources/WordPal/main.swift`（Task 1 的临时占位）

- [ ] **Step 1: 实现设置封装**

`Sources/WordPal/Settings.swift`：

```swift
import Foundation
import Security
import WordKit

enum ReminderMode: Int, CaseIterable, Identifiable {
    case companionAndAuto = 0, companionOnly = 1, menuBarOnly = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .companionAndAuto: "伙伴 + 非全屏自动弹窗"
        case .companionOnly: "仅伙伴提醒"
        case .menuBarOnly: "仅菜单栏通知"
        }
    }
}

struct AppSettings {
    private let d = UserDefaults.standard

    var reminderMode: ReminderMode {
        get { ReminderMode(rawValue: d.integer(forKey: "reminderMode")) ?? .companionAndAuto }
        set { d.set(newValue.rawValue, forKey: "reminderMode") }
    }
    var dailyNewLimit: Int {
        get { d.object(forKey: "dailyNewLimit") == nil ? 15 : d.integer(forKey: "dailyNewLimit") }
        set { d.set(newValue, forKey: "dailyNewLimit") }
    }
    var batchSize: Int {
        get { d.object(forKey: "batchSize") == nil ? 5 : d.integer(forKey: "batchSize") }
        set { d.set(newValue, forKey: "batchSize") }
    }
    var retention: Double {
        get { d.object(forKey: "retention") == nil ? 0.9 : d.double(forKey: "retention") }
        set { d.set(newValue, forKey: "retention") }
    }
    var clipboardPrefill: Bool {
        get { d.object(forKey: "clipboardPrefill") == nil ? true : d.bool(forKey: "clipboardPrefill") }
        set { d.set(newValue, forKey: "clipboardPrefill") }
    }
    var llmBaseURL: String {
        get { d.string(forKey: "llmBaseURL") ?? "" }
        set { d.set(newValue, forKey: "llmBaseURL") }
    }
    var llmModel: String {
        get { d.string(forKey: "llmModel") ?? "" }
        set { d.set(newValue, forKey: "llmModel") }
    }
    var selectedPetId: String? {
        get { d.string(forKey: "selectedPetId") }
        set { d.set(newValue, forKey: "selectedPetId") }
    }
    var companionX: Double {
        get { d.object(forKey: "companionX") == nil ? 40 : d.double(forKey: "companionX") }
        set { d.set(newValue, forKey: "companionX") }
    }
    var companionY: Double {
        get { d.object(forKey: "companionY") == nil ? 300 : d.double(forKey: "companionY") }
        set { d.set(newValue, forKey: "companionY") }
    }

    // API key 存 Keychain
    var llmAPIKey: String {
        get {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.zfy.wordpal.llm",
                kSecAttrAccount as String: "apiKey",
                kSecReturnData as String: true,
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        }
        set {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.zfy.wordpal.llm",
                kSecAttrAccount as String: "apiKey",
            ]
            SecItemDelete(query as CFDictionary)
            guard !newValue.isEmpty else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    var llmConfig: LLMConfig {
        LLMConfig(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
    }
}
```

- [ ] **Step 2: 实现 AppState 与 App 入口**

`Sources/WordPal/AppState.swift`：

```swift
import Foundation
import SwiftUI
import WordKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    let store: Store
    var settings = AppSettings()
    let petLibrary: PetLibrary
    @Published var dueCount = 0
    @Published var words: [Word] = []
    @Published var pets: [PetPack] = []
    @Published var reminderPaused = false

    var scheduler: Scheduler { Scheduler(retention: settings.retention) }
    var llm: LLMClient { LLMClient(config: settings.llmConfig) }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("WordPal", isDirectory: true)
    }

    private init() {
        let dir = Self.supportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = try! Store(path: dir.appendingPathComponent("wordpal.sqlite").path)
        petLibrary = PetLibrary(directory: dir.appendingPathComponent("Pets", isDirectory: true))
        try? FileManager.default.createDirectory(at: petLibrary.directory, withIntermediateDirectories: true)
        refresh()
    }

    func refresh() {
        dueCount = (try? store.dueWords(now: Date(), limit: 999).count) ?? 0
        words = (try? store.allWords()) ?? []
        pets = petLibrary.scan()
    }
}
```

`Sources/WordPal/WordPalApp.swift`（删除 `main.swift` 后创建）：

```swift
import SwiftUI
import AppKit
import WordKit

@main
struct WordPalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            Text("到期单词：\(state.dueCount) 个")
            Button("刷新") { state.refresh() }
            Button(state.reminderPaused ? "恢复提醒" : "暂停提醒") {
                state.reminderPaused.toggle()
            }
            Divider()
            Button("打开数据目录") {
                NSWorkspace.shared.open(AppState.supportDirectory)
            }
            Button("退出") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: state.dueCount > 0 ? "bell.badge" : "book")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
```

- [ ] **Step 3: 打包脚本**

`scripts/Info.plist`：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>WordPal</string>
    <key>CFBundleIdentifier</key><string>dev.zfy.wordpal</string>
    <key>CFBundleName</key><string>单词本</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
```

`scripts/make-app.sh`：

```bash
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="build/WordPal.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/WordPal "$APP/Contents/MacOS/WordPal"
cp scripts/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "✅ $APP"
```

- [ ] **Step 4: 构建并真机验证**

Run: `chmod +x scripts/make-app.sh && bash scripts/make-app.sh`（构建需提权）
Expected: 输出 `✅ build/WordPal.app`

Run: `open build/WordPal.app`（GUI 启动需提权）
Expected: 菜单栏出现书本图标；点开显示"到期单词：0 个"；退出正常

- [ ] **Step 5: Commit**

```bash
git add Sources/WordPal scripts
git commit -m "feat: 菜单栏 App 骨架、设置封装与打包脚本"
```

---

### Task 7: 全局快捷键 + 存词输入面板

**Files:**
- Create: `Sources/WordPal/HotKeyManager.swift`
- Create: `Sources/WordPal/CapturePanel.swift`
- Modify: `Sources/WordPal/WordPalApp.swift`（AppDelegate 启动 HotKeyManager）

- [ ] **Step 1: 实现 HotKeyManager**

```swift
import Foundation
import HotKey

@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()
    private var hotKey: HotKey?

    func start() {
        let hk = HotKey(key: .w, modifiers: [.control, .option])
        hk.keyDownHandler = {
            CapturePanelController.shared.show()
        }
        hotKey = hk
    }
}
```

- [ ] **Step 2: 实现存词面板（UI 部分，流程在 Task 8 接线）**

`Sources/WordPal/CapturePanel.swift`：

```swift
import AppKit
import SwiftUI
import WordKit

@MainActor
final class CapturePanelController {
    static let shared = CapturePanelController()
    private var panel: NSPanel?
    let viewModel = CaptureViewModel()

    func show() {
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 120),
                styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                backing: .buffered, defer: false
            )
            p.title = "存入生词"
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.contentView = NSHostingView(rootView: CaptureView(viewModel: viewModel))
            panel = p
        }
        viewModel.prepare()
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let size = panel!.frame.size
            panel!.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 120))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
    }
}

struct CaptureView: View {
    @ObservedObject var viewModel: CaptureViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("输入单词，或粘贴整句英文…", text: $viewModel.input)
                .textFieldStyle(.roundedBorder)
                .onSubmit { viewModel.submit() }
            switch viewModel.phase {
            case .idle:
                Text("回车查询 · Esc 取消")
                    .font(.caption).foregroundStyle(.secondary)
            case .loading:
                HStack { ProgressView().controlSize(.small); Text("LLM 解析中…").font(.caption) }
            case .error(let message):
                Text(message).font(.caption).foregroundStyle(.red)
            case .candidates:
                CandidateListView(viewModel: viewModel)
            }
        }
        .padding(14)
        .frame(width: 520)
        .onExitCommand { CapturePanelController.shared.close() }
    }
}

struct CandidateListView: View {
    @ObservedObject var viewModel: CaptureViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(viewModel.candidates) { c in
                Toggle(isOn: Binding(
                    get: { viewModel.selected.contains(c.term) },
                    set: { on in
                        if on { viewModel.selected.insert(c.term) } else { viewModel.selected.remove(c.term) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.term).bold()
                            Text(c.phonetic).font(.caption).foregroundStyle(.secondary)
                            if viewModel.duplicates.contains(c.term) {
                                Text("已在生词本").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Text("\(c.pos) \(c.contextMeaning)").font(.callout)
                    }
                }
            }
            HStack {
                Button("存入选中（⏎）") { viewModel.confirm() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(viewModel.selected.isEmpty)
                Button("取消") { CapturePanelController.shared.close() }
            }
        }
    }
}
```

- [ ] **Step 3: AppDelegate 启动快捷键**

修改 `WordPalApp.swift` 的 `AppDelegate`：

```swift
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        HotKeyManager.shared.start()
    }
}
```

- [ ] **Step 4: 构建验证（ViewModel 在 Task 8 实现，本步先建空壳使其编译）**

先创建 `Sources/WordPal/CaptureViewModel.swift` 最小空壳（Task 8 替换为完整实现）：

```swift
import Foundation
import WordKit

@MainActor
final class CaptureViewModel: ObservableObject {
    enum Phase { case idle, loading, error(String), candidates }
    @Published var input = ""
    @Published var phase: Phase = .idle
    @Published var candidates: [CaptureCandidate] = []
    @Published var selected: Set<String> = []
    @Published var duplicates: Set<String> = []
    func prepare() {}
    func submit() {}
    func confirm() {}
}
```

Run: `swift build`（需提权）
Expected: BUILD SUCCEEDED

- [ ] **Step 5: Commit**

```bash
git add Sources/WordPal
git commit -m "feat: 全局快捷键与存词输入面板"
```

---

### Task 8: 存词流程接线（LLM → 候选 → 入库）

**Files:**
- Modify: `Sources/WordPal/CaptureViewModel.swift`（替换空壳为完整实现）

- [ ] **Step 1: 实现完整 CaptureViewModel**

```swift
import Foundation
import AppKit
import WordKit

@MainActor
final class CaptureViewModel: ObservableObject {
    enum Phase { case idle, loading, error(String), candidates }
    @Published var input = ""
    @Published var phase: Phase = .idle
    @Published var candidates: [CaptureCandidate] = []
    @Published var selected: Set<String> = []
    @Published var duplicates: Set<String> = []
    private var sentence = ""
    private var offlineMode = false

    func prepare() {
        input = ""
        phase = .idle
        candidates = []
        selected = []
        duplicates = []
        sentence = ""
        offlineMode = false
        if AppState.shared.settings.clipboardPrefill,
           let clip = NSPasteboard.general.string(forType: .string),
           clip.count <= 500,
           clip.range(of: "[a-zA-Z]", options: .regularExpression) != nil,
           clip.unicodeScalars.allSatisfy({ $0.value < 0x2E80 }) {
            input = clip.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func submit() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        phase = .loading
        let isSentence = text.contains(" ")
        sentence = isSentence ? text : ""
        Task {
            do {
                let result: [CaptureCandidate]
                if isSentence {
                    result = try await AppState.shared.llm.extract(fromSentence: text)
                } else {
                    result = [try await AppState.shared.llm.define(term: text)]
                }
                candidates = result
                selected = Set(result.map { $0.term })
                duplicates = Set(try result.map { $0.term }.filter {
                    try AppState.shared.store.word(forTerm: $0) != nil
                })
                offlineMode = false
                phase = .candidates
            } catch LLMError.notConfigured {
                phase = .error("尚未配置 LLM API，请先在设置中填写（或断网单词兜底见下）")
                offerOfflineFallback(text: text, isSentence: isSentence)
            } catch {
                offerOfflineFallback(text: text, isSentence: isSentence)
            }
        }
    }

    private func offerOfflineFallback(text: String, isSentence: Bool) {
        if isSentence {
            phase = .error("解析失败且整句无法离线拆分，请检查网络/设置后重试，或改为输入单个词")
        } else {
            candidates = [CaptureCandidate(term: text)]
            selected = [text]
            offlineMode = true
            phase = .candidates
        }
    }

    func confirm() {
        let store = AppState.shared.store
        let scheduler = AppState.shared.scheduler
        let settings = AppState.shared.settings
        var todayCount = (try? store.newWordsToday(now: Date())) ?? 0
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        for c in candidates where selected.contains(c.term) {
            if duplicates.contains(c.term) { continue }
            var card = scheduler.newCard()
            if todayCount >= settings.dailyNewLimit {
                card.due = tomorrow
            } else {
                todayCount += 1
            }
            let word = Word(
                term: c.term, phonetic: c.phonetic, pos: c.pos,
                contextMeaning: c.contextMeaning, generalMeaning: c.generalMeaning,
                sentence: sentence, needsDefinition: offlineMode
            )
            _ = try? store.insertWord(word, card: card)
        }
        AppState.shared.refresh()
        CapturePanelController.shared.close()
    }
}
```

- [ ] **Step 2: 构建**

Run: `swift build`
Expected: BUILD SUCCEEDED

- [ ] **Step 3: 真机验收（需先配置 LLM API；无 key 时验收离线兜底路径）**

Run: `bash scripts/make-app.sh && open build/WordPal.app`
验收清单：
1. 任意应用内按 ⌃⌥W → 面板弹出且输入框聚焦
2. 复制一句英文后按快捷键 → 剪贴板内容已预填
3. 输入 `This package has been deprecated in favor of the new identity packages.` 回车 → 候选含 deprecated / identity，释义为句中语境义
4. 勾选存入 → 菜单栏刷新后词数增加；重复存同一词 → 显示"已在生词本"且不重复入库
5. 断网输入单词 `resilient` → 仍可存下（释义待补全）

- [ ] **Step 4: Commit**

```bash
git add Sources/WordPal/CaptureViewModel.swift
git commit -m "feat: 存词闭环（LLM 提取/离线兜底/重复检测/每日上限）"
```

---

### Task 9: SystemState + 复习闪卡面板

**Files:**
- Create: `Sources/WordPal/SystemState.swift`
- Create: `Sources/WordPal/ReviewPanel.swift`

- [ ] **Step 1: 实现 SystemState（全屏 / 专注检测）**

```swift
import AppKit
import CoreGraphics

enum SystemState {
    /// 当前 Space 是否有其他 App 的全屏窗口（窗口 layer 0 且尺寸等于某块屏幕）
    static var isFullscreen: Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens.map { $0.frame }
        let ownPID = Int32(ProcessInfo.processInfo.processIdentifier)
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if screens.contains(where: { abs($0.width - bounds.width) < 2 && abs($0.height - bounds.height) < 2 }) {
                return true
            }
        }
        return false
    }

    /// 专注模式（读取系统 DND 断言文件，只读，尽力而为）
    static var isFocusOn: Bool {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = obj["storeAssertionRecords"] as? [Any] else { return false }
        return !records.isEmpty
    }

    static var isSuppressed: Bool { isFullscreen || isFocusOn }
}
```

说明：屏幕共享的可靠检测无公开 API，MVP 以全屏 + 专注为准（规格已同步注明）。

- [ ] **Step 2: 实现复习面板**

`Sources/WordPal/ReviewPanel.swift`：

```swift
import AppKit
import SwiftUI
import WordKit
import FSRS

extension Notification.Name {
    static let wordpalReviewFinished = Notification.Name("wordpalReviewFinished")
    static let wordpalSnooze = Notification.Name("wordpalSnooze")
    static let wordpalRequestReview = Notification.Name("wordpalRequestReview")
    static let wordpalDueChanged = Notification.Name("wordpalDueChanged")
}

@MainActor
final class ReviewViewModel: ObservableObject {
    @Published var items: [(Word, Card)] = []
    @Published var index = 0
    @Published var flipped = false

    var current: (Word, Card)? { items.indices.contains(index) ? items[index] : nil }
    var isLeech: Bool { (current?.0.leechCount ?? 0) >= 4 }

    func rate(_ rating: Int) {
        guard let (word, card) = current else { return }
        let store = AppState.shared.store
        let recent = (try? store.recentRatings(wordId: word.id, limit: 5)) ?? []
        guard let outcome = try? AppState.shared.scheduler.review(
            wordId: word.id, card: card, rating: rating, recentRatings: recent
        ) else { return }
        try? store.saveReview(wordId: word.id, card: outcome.card, entry: outcome.entry,
                              status: outcome.status, leechCount: outcome.card.lapses)
        flipped = false
        if index + 1 >= items.count {
            NotificationCenter.default.post(name: .wordpalReviewFinished, object: items.count)
            ReviewPanelController.shared.close()
            AppState.shared.refresh()
        } else {
            index += 1
        }
    }
}

@MainActor
final class ReviewPanelController {
    static let shared = ReviewPanelController()
    let viewModel = ReviewViewModel()
    private var panel: NSPanel?
    private var dismissTimer: Timer?

    func show(items: [(Word, Card)]) {
        guard !items.isEmpty else { return }
        viewModel.items = items
        viewModel.index = 0
        viewModel.flipped = false
        if panel == nil {
            let p = KeyablePanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
                styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                backing: .buffered, defer: false
            )
            p.title = "复习"
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.contentView = NSHostingView(rootView: ReviewView(viewModel: viewModel))
            panel = p
        }
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let size = panel!.frame.size
            panel!.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 100))
        }
        panel?.makeKeyAndOrderFront(nil)
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { _ in
            Task { @MainActor in
                NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
                ReviewPanelController.shared.close()
            }
        }
    }

    func close() {
        dismissTimer?.invalidate()
        panel?.orderOut(nil)
    }
}

/// 能接收键盘的浮动面板：空格翻面 / 1·2·3 自评 / Esc 顺延
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        let vm = ReviewPanelController.shared.viewModel
        switch event.charactersIgnoringModifiers {
        case " ": vm.flipped = true
        case "1": if vm.flipped { vm.rate(1) }
        case "2": if vm.flipped { vm.rate(2) }
        case "3": if vm.flipped { vm.rate(3) }
        case "\u{1b}":
            NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
            ReviewPanelController.shared.close()
        default: super.keyDown(with: event)
        }
    }
}

struct ReviewView: View {
    @ObservedObject var viewModel: ReviewViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let (word, _) = viewModel.current {
                HStack {
                    Text("第 \(viewModel.index + 1) / \(viewModel.items.count) 个")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("稍后（Esc）") {
                        NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
                        ReviewPanelController.shared.close()
                    }.buttonStyle(.plain).font(.caption)
                }
                ProgressView(value: Double(viewModel.index), total: Double(viewModel.items.count))
                if viewModel.isLeech {
                    Label("难词：试试结合原句语境或词根来记", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text(word.term).font(.largeTitle).bold()
                Text(word.phonetic).font(.callout).foregroundStyle(.secondary)
                if viewModel.flipped {
                    Text("\(word.pos) \(word.contextMeaning)").font(.title3)
                    if !word.sentence.isEmpty {
                        Text(word.sentence).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("不认识（1）") { viewModel.rate(1) }
                        Button("模糊（2）") { viewModel.rate(2) }
                        Button("认识（3）") { viewModel.rate(3) }.keyboardShortcut(.defaultAction)
                    }
                } else {
                    Text("心里想意思，再翻面核对").font(.caption).foregroundStyle(.secondary)
                    Button("显示释义（空格）") { viewModel.flipped = true }
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .frame(width: 420)
    }
}
```

- [ ] **Step 3: 构建 + 手动验证**

Run: `swift build`
Expected: BUILD SUCCEEDED

临时验证（lldb 或临时菜单按钮均可，推荐加临时菜单项）：在 `WordPalApp.swift` 菜单加 `Button("测试复习") { ... }` 构造一个 due 词调用 `ReviewPanelController.shared.show(items:)`，验证翻面/评分/键盘/Esc 后删除该临时按钮。

- [ ] **Step 4: Commit**

```bash
git add Sources/WordPal/SystemState.swift Sources/WordPal/ReviewPanel.swift
git commit -m "feat: 全屏/专注检测与不抢焦点复习闪卡面板"
```

---

### Task 10: 精灵动画 + 桌面伙伴面板

**Files:**
- Create: `Sources/WordPal/SpriteAnimator.swift`
- Create: `Sources/WordPal/CompanionPanel.swift`
- Modify: `Sources/WordPal/WordPalApp.swift`（AppDelegate 启动 CompanionPanelController）

- [ ] **Step 1: 实现 SpriteAnimator**

```swift
import AppKit
import SwiftUI
import WordKit

final class SpriteAnimator: NSView {
    private var frames: [CGImage] = []
    private var index = 0
    private var timer: Timer?
    private var fps: Double = 6

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setFrames(_ frames: [CGImage], fps: Double) {
        self.frames = frames
        self.fps = fps
        index = 0
        showFrame()
        timer?.invalidate()
        guard frames.count > 1 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / fps, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.index = (self.index + 1) % self.frames.count
                self.showFrame()
            }
        }
    }

    private func showFrame() {
        layer?.contents = frames.isEmpty ? nil : frames[index]
    }
}

struct SpriteView: NSViewRepresentable {
    let frames: [CGImage]
    let fps: Double
    func makeNSView(context: Context) -> SpriteAnimator {
        let v = SpriteAnimator(frame: NSRect(x: 0, y: 0, width: 96, height: 104))
        v.setFrames(frames, fps: fps)
        return v
    }
    func updateNSView(_ nsView: SpriteAnimator, context: Context) {
        nsView.setFrames(frames, fps: fps)
    }
}
```

- [ ] **Step 2: 实现 CompanionPanel**

```swift
import AppKit
import SwiftUI
import WordKit

@MainActor
final class CompanionModel: ObservableObject {
    @Published var dueCount = 0
    @Published var happy = false
    @Published var frames: [CGImage] = []
    @Published var fps: Double = 6
    @Published var hasPet = false
}

@MainActor
final class CompanionPanelController: NSObject, NSWindowDelegate {
    static let shared = CompanionPanelController()
    let model = CompanionModel()
    private var panel: NSPanel?
    private var frameCache: [String: [CGImage]] = [:]
    private var happyTask: Task<Void, Never>?

    func start() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 140, height: 170),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: CompanionView(model: model))
        let s = AppState.shared.settings
        p.setFrameOrigin(NSPoint(x: s.companionX, y: s.companionY))
        panel = p
        refreshFrames()
        updateVisibility()

        NotificationCenter.default.addObserver(forName: .wordpalDueChanged, object: nil, queue: .main) { [weak self] note in
            let count = (note.userInfo?["count"] as? Int) ?? 0
            Task { @MainActor in
                self?.model.dueCount = count
                self?.refreshFrames()
                self?.updateVisibility()
            }
        }
        NotificationCenter.default.addObserver(forName: .wordpalReviewFinished, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.playHappy() }
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let p = panel else { return }
        AppState.shared.settings.companionX = p.frame.origin.x
        AppState.shared.settings.companionY = p.frame.origin.y
    }

    private var selectedPack: PetPack? {
        let pets = AppState.shared.pets
        let id = AppState.shared.settings.selectedPetId
        return pets.first { $0.id == id } ?? pets.first
    }

    private var currentState: PetState {
        if model.happy { return .jumping }
        return model.dueCount > 0 ? .waving : .idle
    }

    func refreshFrames() {
        guard let pack = selectedPack else {
            model.hasPet = false
            model.frames = []
            return
        }
        model.hasPet = true
        let state = currentState
        let key = pack.id + ":" + String(state.rawValue)
        if let cached = frameCache[key] {
            model.frames = cached
        } else {
            let frames = (try? AppState.shared.petLibrary.frames(pack: pack, state: state)) ?? []
            frameCache[key] = frames
            model.frames = frames
        }
        model.fps = state == .idle ? 6 : 8
    }

    private func playHappy() {
        model.happy = true
        refreshFrames()
        happyTask?.cancel()
        happyTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.model.happy = false
            self?.model.dueCount = 0
            self?.refreshFrames()
            self?.updateVisibility()
        }
    }

    func updateVisibility() {
        let mode = AppState.shared.settings.reminderMode
        let hidden = mode == .menuBarOnly || SystemState.isSuppressed
        if hidden {
            panel?.orderOut(nil)
        } else {
            panel?.orderFrontRegardless()
        }
    }
}

struct CompanionView: View {
    @ObservedObject var model: CompanionModel

    var body: some View {
        VStack(spacing: 4) {
            if model.dueCount > 0 {
                Text("\(model.dueCount) 个词想你啦")
                    .font(.caption)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.2)))
            }
            Button {
                NotificationCenter.default.post(name: .wordpalRequestReview, object: nil)
            } label: {
                if model.hasPet && !model.frames.isEmpty {
                    SpriteView(frames: model.frames, fps: model.fps)
                        .frame(width: 96, height: 104)
                } else {
                    Image(systemName: "cat.fill")
                        .resizable().scaledToFit()
                        .frame(width: 64, height: 64)
                        .padding(16)
                        .background(Circle().fill(Color.accentColor.opacity(0.15)))
                }
            }
            .buttonStyle(.plain)
        }
        .frame(width: 140, height: 170, alignment: .bottom)
    }
}
```

- [ ] **Step 3: AppDelegate 启动伙伴**

`WordPalApp.swift` 的 `applicationDidFinishLaunching` 追加：

```swift
CompanionPanelController.shared.start()
```

- [ ] **Step 4: 构建 + 真机验收**

Run: `bash scripts/make-app.sh && open build/WordPal.app`
验收：
1. `cp -R /Users/zfy/Downloads/kun-like ~/Library/Application\ Support/WordPal/Pets/` 后重启 app → 左侧出现 Kun Like 待机动画
2. 拖拽伙伴到别处 → 重启后位置记住
3. 无宠物包时显示占位猫；点击伙伴不崩溃（复习请求通知在 Task 11 接线）

- [ ] **Step 5: Commit**

```bash
git add Sources/WordPal/SpriteAnimator.swift Sources/WordPal/CompanionPanel.swift Sources/WordPal/WordPalApp.swift
git commit -m "feat: 精灵动画与桌面伙伴浮动面板"
```

---

### Task 11: ReminderScheduler 总装（到期检查 + 三档模式 + 顺延）

**Files:**
- Create: `Sources/WordPal/ReminderScheduler.swift`
- Modify: `Sources/WordPal/WordPalApp.swift`（AppDelegate 启动）
- Modify: `Sources/WordPal/ReviewPanel.swift`（关窗=顺延）

- [ ] **Step 1: 实现 ReminderScheduler**

```swift
import AppKit
import UserNotifications
import WordKit

@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    private var timer: Timer?
    private var snoozedUntil: Date?
    private var lastNotifiedAt: Date?

    func start() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: .wordpalSnooze, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.snoozedUntil = Date().addingTimeInterval(1800) }
        }
        NotificationCenter.default.addObserver(forName: .wordpalRequestReview, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.startReview() }
        }
        tick()
    }

    func tick() {
        let state = AppState.shared
        state.refresh()
        NotificationCenter.default.post(name: .wordpalDueChanged, object: nil, userInfo: ["count": state.dueCount])
        CompanionPanelController.shared.updateVisibility()
        guard !state.reminderPaused, state.dueCount > 0 else { return }
        if let until = snoozedUntil {
            if Date() < until { return }
            snoozedUntil = nil
        }
        switch state.settings.reminderMode {
        case .menuBarOnly:
            if lastNotifiedAt == nil || Date().timeIntervalSince(lastNotifiedAt!) > 1800 {
                lastNotifiedAt = Date()
                postNotification(count: state.dueCount)
            }
        case .companionOnly:
            break // 角标已通过 wordpalDueChanged 更新
        case .companionAndAuto:
            if !SystemState.isSuppressed { startReview() }
        }
    }

    func startReview() {
        let items = (try? AppState.shared.store.dueWords(now: Date(), limit: AppState.shared.settings.batchSize)) ?? []
        ReviewPanelController.shared.show(items: items)
    }

    private func postNotification(count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "单词本"
        content.body = "\(count) 个单词到期，点菜单栏开始复习"
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
```

- [ ] **Step 2: 关窗=顺延 + AppDelegate 启动**

`ReviewPanel.swift`：`ReviewPanelController` 改为继承 `NSObject, NSWindowDelegate`，创建 panel 后设 `p.delegate = self`，并加：

```swift
func windowWillClose(_ notification: Notification) {
    NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
}
```

`WordPalApp.swift` 的 `applicationDidFinishLaunching` 追加：

```swift
ReminderScheduler.shared.start()
```

- [ ] **Step 3: 构建 + 真机验收**

Run: `bash scripts/make-app.sh && open build/WordPal.app`
1. 存一个词后执行：`sqlite3 ~/Library/Application\ Support/WordPal/wordpal.sqlite "UPDATE card SET dueAt = 0"`
2. 60 秒内：伙伴冒角标 + 自动弹出复习面板（默认模式）
3. 自评"认识"→ 面板关闭；sqlite 查 `SELECT dueAt FROM card` 已变为未来时间
4. 再改 dueAt=0，播放全屏视频 → 60 秒内不弹窗、伙伴隐身；退出全屏后补弹
5. Esc 顺延 → 30 分钟内不再自动弹（伙伴角标保留）

- [ ] **Step 4: Commit**

```bash
git add Sources/WordPal/ReminderScheduler.swift Sources/WordPal/ReviewPanel.swift Sources/WordPal/WordPalApp.swift
git commit -m "feat: 到期调度总装（三档模式/不打扰/顺延/关窗顺延）"
```

---

### Task 12: 词库列表

**Files:**
- Create: `Sources/WordPal/WordListView.swift`
- Modify: `Sources/WordPal/WordPalApp.swift`（菜单加"词库"）

- [ ] **Step 1: 实现词库窗口**

```swift
import AppKit
import SwiftUI
import WordKit

@MainActor
final class WordListController {
    static let shared = WordListController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered, defer: false
            )
            w.title = "词库"
            w.contentView = NSHostingView(rootView: WordListView())
            w.center()
            window = w
        }
        AppState.shared.refresh()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct WordListView: View {
    @ObservedObject private var state = AppState.shared
    @State private var search = ""

    var filtered: [Word] {
        search.isEmpty ? state.words : state.words.filter {
            $0.term.localizedCaseInsensitiveContains(search) || $0.contextMeaning.contains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            TextField("搜索单词或释义…", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding([.top, .horizontal])
            List(filtered) { word in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(word.term).bold()
                            Text(word.phonetic).font(.caption).foregroundStyle(.secondary)
                            if word.leechCount >= 4 {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            if word.needsDefinition {
                                Text("待补全").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Text("\(word.pos) \(word.contextMeaning)").font(.callout)
                        if !word.sentence.isEmpty {
                            Text(word.sentence).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(statusLabel(word.status)).font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
                .contextMenu {
                    Button("重置进度") {
                        try? state.store.resetProgress(wordId: word.id, card: state.scheduler.newCard())
                        state.refresh()
                    }
                    if word.status == .archived {
                        Button("恢复到学习中") {
                            try? state.store.setStatus(wordId: word.id, status: .learning)
                            state.refresh()
                        }
                    } else {
                        Button("归档") {
                            try? state.store.setStatus(wordId: word.id, status: .archived)
                            state.refresh()
                        }
                    }
                    Divider()
                    Button("删除", role: .destructive) {
                        try? state.store.deleteWord(wordId: word.id)
                        state.refresh()
                    }
                }
            }
        }
    }

    private func statusLabel(_ s: WordStatus) -> String {
        switch s {
        case .learning: "学习中"
        case .graduated: "已掌握"
        case .archived: "已归档"
        }
    }
}
```

- [ ] **Step 2: 菜单加入口**

`WordPalApp.swift` 菜单中"打开数据目录"之前加：

```swift
Button("词库") { WordListController.shared.show() }
```

- [ ] **Step 3: 构建 + 验收**

Run: `bash scripts/make-app.sh && open build/WordPal.app`
验收：词库显示已存单词（含原句/状态）；搜索过滤；右键归档后不再出现在到期查询；重置进度后状态回"学习中"；删除生效。

- [ ] **Step 4: Commit**

```bash
git add Sources/WordPal/WordListView.swift Sources/WordPal/WordPalApp.swift
git commit -m "feat: 词库列表（搜索/归档/重置/删除）"
```

---

### Task 13: 设置页（API / 快捷键 / 模式 / 宠物管理）

**Files:**
- Create: `Sources/WordPal/SettingsView.swift`
- Modify: `Sources/WordPal/Settings.swift`（加 hotkeyPreset）
- Modify: `Sources/WordPal/HotKeyManager.swift`（按预设注册）
- Modify: `Sources/WordPal/WordPalApp.swift`（菜单加"设置"）

- [ ] **Step 1: 设置模型加快捷键预设**

`Settings.swift` 的 `AppSettings` 追加：

```swift
var hotkeyPreset: Int {
    get { d.object(forKey: "hotkeyPreset") == nil ? 0 : d.integer(forKey: "hotkeyPreset") }
    set { d.set(newValue, forKey: "hotkeyPreset") }
}
```

`HotKeyManager.swift` 替换为：

```swift
import AppKit
import HotKey

@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()
    private var hotKey: HotKey?

    static let presets: [(key: Key, modifiers: NSEvent.ModifierFlags, label: String)] = [
        (.w, [.control, .option], "⌃⌥W"),
        (.w, [.command, .option], "⌥⌘W"),
        (.e, [.control, .option], "⌃⌥E"),
        (.v, [.command, .shift], "⇧⌘V"),
    ]

    func start() {
        apply(preset: AppState.shared.settings.hotkeyPreset)
    }

    func apply(preset: Int) {
        let p = Self.presets[preset % Self.presets.count]
        let hk = HotKey(key: p.key, modifiers: p.modifiers)
        hk.keyDownHandler = { CapturePanelController.shared.show() }
        hotKey = hk
    }
}
```

- [ ] **Step 2: 实现设置窗口**

```swift
import AppKit
import SwiftUI
import WordKit

@MainActor
final class SettingsController {
    static let shared = SettingsController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            w.title = "设置"
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab().tabItem { Label("通用", systemImage: "gear") }
            LLMSettingsTab().tabItem { Label("LLM", systemImage: "brain") }
            PetSettingsTab().tabItem { Label("宠物", systemImage: "pawprint") }
        }
        .frame(width: 560, height: 460)
    }
}

struct GeneralSettingsTab: View {
    @ObservedObject private var state = AppState.shared
    @State private var mode = AppState.shared.settings.reminderMode
    @State private var dailyLimit = AppState.shared.settings.dailyNewLimit
    @State private var batchSize = AppState.shared.settings.batchSize
    @State private var retention = AppState.shared.settings.retention
    @State private var prefill = AppState.shared.settings.clipboardPrefill
    @State private var hotkey = AppState.shared.settings.hotkeyPreset

    var body: some View {
        Form {
            Picker("提醒模式", selection: $mode) {
                ForEach(ReminderMode.allCases) { Text($0.label).tag($0) }
            }
            .onChange(of: mode) { _, new in
                AppState.shared.settings.reminderMode = new
                CompanionPanelController.shared.updateVisibility()
            }
            Picker("存词快捷键", selection: $hotkey) {
                ForEach(Array(HotKeyManager.presets.enumerated()), id: \.offset) { i, p in
                    Text(p.label).tag(i)
                }
            }
            .onChange(of: hotkey) { _, new in
                AppState.shared.settings.hotkeyPreset = new
                HotKeyManager.shared.apply(preset: new)
            }
            Stepper("每日新词上限：\(dailyLimit)", value: $dailyLimit, in: 1...50)
                .onChange(of: dailyLimit) { _, new in AppState.shared.settings.dailyNewLimit = new }
            Stepper("每次复习词数：\(batchSize)", value: $batchSize, in: 1...20)
                .onChange(of: batchSize) { _, new in AppState.shared.settings.batchSize = new }
            VStack(alignment: .leading) {
                Text("目标记忆保持率：\(Int(retention * 100))%")
                Slider(value: $retention, in: 0.7...0.97, step: 0.01)
                    .onChange(of: retention) { _, new in AppState.shared.settings.retention = new }
            }
            Toggle("快捷键唤起时预填剪贴板英文", isOn: $prefill)
                .onChange(of: prefill) { _, new in AppState.shared.settings.clipboardPrefill = new }
        }
        .padding()
    }
}

struct LLMSettingsTab: View {
    @State private var baseURL = AppState.shared.settings.llmBaseURL
    @State private var model = AppState.shared.settings.llmModel
    @State private var apiKey = AppState.shared.settings.llmAPIKey
    @State private var testResult = ""

    var body: some View {
        Form {
            TextField("Base URL（如 https://api.deepseek.com/v1）", text: $baseURL)
                .onChange(of: baseURL) { _, new in AppState.shared.settings.llmBaseURL = new }
            TextField("模型（如 deepseek-chat）", text: $model)
                .onChange(of: model) { _, new in AppState.shared.settings.llmModel = new }
            SecureField("API Key（存 Keychain）", text: $apiKey)
                .onChange(of: apiKey) { _, new in AppState.shared.settings.llmAPIKey = new }
            HStack {
                Button("测试连接") {
                    testResult = "测试中…"
                    Task {
                        do {
                            _ = try await AppState.shared.llm.testConnection()
                            testResult = "✅ 连接成功"
                        } catch {
                            testResult = "❌ \(error)"
                        }
                    }
                }
                Text(testResult).font(.caption)
            }
            Text("兼容 OpenAI 接口：DeepSeek / 通义 / OpenAI 等均可。只发送你主动提交的词或句。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }
}

struct PetSettingsTab: View {
    @ObservedObject private var state = AppState.shared
    @State private var importError = ""

    var body: some View {
        VStack(alignment: .leading) {
            List(state.pets) { pack in
                HStack {
                    VStack(alignment: .leading) {
                        Text(pack.displayName).bold()
                        Text(pack.description).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if AppState.shared.settings.selectedPetId == pack.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("选用") {
                            AppState.shared.settings.selectedPetId = pack.id
                            CompanionPanelController.shared.refreshFrames()
                        }
                    }
                }
            }
            if !importError.isEmpty {
                Text(importError).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Button("导入宠物包…") { importPack() }
                Button("打开宠物目录") { NSWorkspace.shared.open(state.petLibrary.directory) }
            }
            Text("支持 petdex.dev 下载的宠物包（文件夹或 zip），v1/v2 精灵图自动识别。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls { importURL(url) }
            return true
        }
    }

    private func importPack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            importURL(url)
        }
    }

    private func importURL(_ url: URL) {
        importError = ""
        let dest = state.petLibrary.directory.appendingPathComponent(url.deletingPathExtension().lastPathComponent)
        do {
            if url.pathExtension == "zip" {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                process.arguments = ["-xk", url.path, dest.path]
                try process.run()
                process.waitUntilExit()
            } else {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
            }
            _ = try state.petLibrary.validate(directory: dest)
            state.refresh()
            CompanionPanelController.shared.refreshFrames()
        } catch {
            importError = "导入失败：\(error)"
            try? FileManager.default.removeItem(at: dest)
        }
    }
}
```

- [ ] **Step 3: 菜单加入口 + 构建验收**

`WordPalApp.swift` 菜单"词库"后加：

```swift
Button("设置") { SettingsController.shared.show() }
```

Run: `bash scripts/make-app.sh && open build/WordPal.app`
验收：设置三 Tab 可用；改快捷键后新组合生效；LLM 测试连接返回真实结果；拖拽 kun-like 文件夹到宠物 Tab → 校验通过并可选用；拖入非法 zip → 明确报错且不留残留目录。

- [ ] **Step 4: Commit**

```bash
git add Sources/WordPal/SettingsView.swift Sources/WordPal/Settings.swift Sources/WordPal/HotKeyManager.swift Sources/WordPal/WordPalApp.swift
git commit -m "feat: 设置页（LLM/快捷键/模式/宠物包管理）"
```

---

### Task 14: 补全收尾（待补全释义 / 冷藏抽查 / 开机启动）+ 总验收

**Files:**
- Modify: `Sources/WordKit/Store.swift`（加冷藏抽查查询）
- Modify: `Sources/WordPal/ReminderScheduler.swift`（tick 内补全 + 抽查）
- Modify: `Sources/WordPal/SettingsView.swift`（开机启动开关）
- Test: `Tests/WordKitTests/StoreTests.swift`（追加抽查测试）
- Create: `README.md`

- [ ] **Step 1: 写失败的测试（冷藏抽查）**

追加到 `StoreTests.swift`：

```swift
func testSpotCheckRevivesOldGraduated() throws {
    let now = Date()
    let id = try store.insertWord(Word(term: "old"), card: scheduler.newCard())
    try store.setStatus(wordId: id, status: .graduated)
    var card = scheduler.newCard()
    card.due = now.addingTimeInterval(-86400 * 100)
    card.lastReview = now.addingTimeInterval(-86400 * 100)
    try store.saveReview(wordId: id, card: card,
                         entry: ReviewEntry(wordId: id, rating: 3, reviewedAt: now.addingTimeInterval(-86400 * 100), scheduledDays: 30),
                         status: .graduated, leechCount: 0)
    let revived = try store.spotCheckGraduated(now: now, olderThanDays: 90)
    XCTAssertEqual(revived, 1)
    XCTAssertEqual(try store.word(id: id)?.status, .learning)
    XCTAssertEqual(try store.dueWords(now: now, limit: 5).count, 1)
}
```

Run: `swift test --filter StoreTests/testSpotCheckRevivesOldGraduated`
Expected: 编译失败 `value of type 'Store' has no member 'spotCheckGraduated'`

- [ ] **Step 2: 实现 Store.spotCheckGraduated**

```swift
/// 毕业词超过 olderThanDays 未复习 → 回到学习中并立即到期（冷藏抽查）。返回处理数量。
public func spotCheckGraduated(now: Date, olderThanDays: Int) throws -> Int {
    let cutoff = now.addingTimeInterval(-Double(olderThanDays) * 86400).timeIntervalSince1970
    return try dbQueue.write { db in
        let ids = try Int64.fetchAll(db, sql: """
            SELECT word.id FROM word JOIN card ON card.wordId = word.id
            WHERE word.status = 'graduated' AND card.dueAt < ?
            """, arguments: [cutoff])
        for id in ids {
            try db.execute(sql: "UPDATE word SET status = 'learning' WHERE id = ?", arguments: [id])
            try db.execute(sql: "UPDATE card SET dueAt = ? WHERE wordId = ?",
                           arguments: [now.timeIntervalSince1970, id])
        }
        return ids.count
    }
}
```

注意：抽查用 card.dueAt（毕业时的下次到期日）作为"久未复习"判据，比 lastReview 更直接。

Run: `swift test --filter StoreTests`
Expected: 全部 PASS（含新测试）

- [ ] **Step 3: tick 内接线补全与抽查**

`ReminderScheduler.tick()` 开头（`state.refresh()` 之前）追加：

```swift
// 冷藏抽查：毕业 90 天未复习的词回来抽查一次
_ = try? AppState.shared.store.spotCheckGraduated(now: Date(), olderThanDays: 90)
// 断网兜底存的词，联网后自动补全释义（每 tick 最多 3 个）
if AppState.shared.settings.llmConfig.isConfigured {
    let pending = (try? AppState.shared.store.pendingDefinitions()) ?? []
    for word in pending.prefix(3) {
        Task {
            if let c = try? await AppState.shared.llm.define(term: word.term) {
                try? AppState.shared.store.updateDefinition(
                    wordId: word.id, phonetic: c.phonetic, pos: c.pos,
                    contextMeaning: c.contextMeaning, generalMeaning: c.generalMeaning
                )
                AppState.shared.refresh()
            }
        }
    }
}
```

- [ ] **Step 4: 开机启动开关**

`SettingsView.swift` 的 `GeneralSettingsTab` 追加（import ServiceManagement）：

```swift
@State private var launchAtLogin = SMAppService.mainApp.status == .enabled

Toggle("开机启动", isOn: $launchAtLogin)
    .onChange(of: launchAtLogin) { _, new in
        do {
            if new { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
```

- [ ] **Step 5: README**

`README.md`：

```markdown
# 单词本 WordPal

macOS 桌面生词本：⌃⌥W 存词（支持整句 LLM 语境提取），FSRS 间隔重复，桌面伙伴提醒复习。

## 构建运行

    bash scripts/make-app.sh
    open build/WordPal.app

## 使用

1. 设置 → LLM：填 Base URL / 模型 / API Key（OpenAI 兼容）
2. 任意应用按 ⌃⌥W，输入单词或整句，回车，勾选存入
3. 到期时伙伴冒角标 / 自动弹窗：空格翻面，1/2/3 自评，Esc 顺延
4. 设置 → 宠物：拖入 petdex.dev 下载的宠物包即可换形象

## 开发

    swift test          # WordKit 单元测试
    swift build         # 调试构建

设计文档：docs/superpowers/specs/2026-12-08-wordpal-design.md
实现计划：docs/superpowers/plans/2026-12-08-wordpal-mvp.md
```

- [ ] **Step 6: 总验收（对照规格 MVP 清单逐项过）**

1. ⌃⌥W 存词：整句提取 deprecated/identity ✓；断网兜底 ✓；重复检测 ✓；每日上限（连续存 16 个，第 16 个 dueAt 为明天）✓
2. 复习：到期自动弹窗 ✓；三键 + 键盘 ✓；Esc/关窗/60s 无操作顺延 ✓；leech 提示（sqlite 改 leechCount=4 后弹窗出提示）✓
3. 伙伴：kun-like 导入 ✓；待机/提醒/开心动画 ✓；拖拽记忆 ✓；全屏/专注隐身 ✓
4. 三档模式切换 ✓；菜单栏通知（仅菜单栏模式）✓
5. 词库：搜索/归档/重置/删除 ✓；设置：API 测试/快捷键切换/上限/保持率 ✓
6. 毕业：sqlite 构造 scheduledDays≥30 + 连续 3 次 good → 状态 graduated 不再弹窗 ✓；冷藏抽查测试通过 ✓
7. `swift test` 全绿；`bash scripts/make-app.sh` 成功

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: 待补全释义/冷藏抽查/开机启动与 README，MVP 总验收"
```

---

## Self-Review 记录

- **规格覆盖**：记忆模型→Task 2；存词→Task 7/8；调度与不打扰→Task 9/11；伙伴与宠物包→Task 5/10/13；词库→Task 12；设置→Task 13；保护机制→Task 2/8/14；毕业与冷藏→Task 2/14。屏幕共享检测无公开 API，规格已注明 MVP 以全屏+专注为准。
- **类型一致性**：`Scheduler.review(wordId:card:rating:recentRatings:now:)`、`Store.recentRatings`（旧→新）、`PetLibrary.frames(pack:state:)`、通知名（Task 9 定义，10/11 使用）、`ReminderMode`（Task 6 定义）均已交叉核对。
- **已知风险**：GRDB Row 类型推断如报错按 Task 3 注释加显式标注；swift-fsrs 的 `next` 抛错已用 `try?` 兜底；专注模式读取私有 plist 属尽力检测。

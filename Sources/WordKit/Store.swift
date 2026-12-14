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
                    needsDefinition INTEGER NOT NULL DEFAULT 0,
                    relatedForms TEXT NOT NULL DEFAULT '[]'
                )
                """)
            // 旧库升级：补 relatedForms 列
            let hasRelated = try Bool.fetchOne(
                db,
                sql: "SELECT COUNT(*) > 0 FROM pragma_table_info('word') WHERE name = 'relatedForms'"
            ) ?? false
            if !hasRelated {
                try db.execute(sql: "ALTER TABLE word ADD COLUMN relatedForms TEXT NOT NULL DEFAULT '[]'")
            }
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
        let id: Int64 = row["id"]
        let term: String = row["term"]
        let phonetic: String = row["phonetic"]
        let pos: String = row["pos"]
        let contextMeaning: String = row["contextMeaning"]
        let generalMeaning: String = row["generalMeaning"]
        let sentence: String = row["sentence"]
        let source: String = row["source"]
        let statusRaw: String = row["status"]
        let leechCount: Int = row["leechCount"]
        let createdAt: Double = row["createdAt"]
        let needsDefinition: Int64 = row["needsDefinition"]
        let relatedRaw: String = (row["relatedForms"] as String?) ?? "[]"
        return Word(
            id: id, term: term, phonetic: phonetic, pos: pos,
            contextMeaning: contextMeaning, generalMeaning: generalMeaning,
            sentence: sentence, source: source,
            status: WordStatus(rawValue: statusRaw) ?? .learning,
            leechCount: leechCount,
            createdAt: Date(timeIntervalSince1970: createdAt),
            needsDefinition: needsDefinition != 0,
            relatedForms: RelatedForms.sanitize(
                RelatedForms.decodeJSON(relatedRaw),
                primaryTerm: term
            )
        )
    }

    private static func card(fromJSON json: String) throws -> Card {
        try JSONDecoder().decode(Card.self, from: Data(json.utf8))
    }

    public func insertWord(_ word: Word, card: Card) throws -> Int64 {
        let json = String(data: try JSONEncoder().encode(card), encoding: .utf8)!
        return try dbQueue.write { db in
            let relatedJSON = RelatedForms.encodeJSON(
                RelatedForms.sanitize(word.relatedForms, primaryTerm: word.term)
            )
            try db.execute(sql: """
                INSERT INTO word (term, phonetic, pos, contextMeaning, generalMeaning, sentence, source, status, leechCount, createdAt, needsDefinition, relatedForms)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [
                    word.term, word.phonetic, word.pos, word.contextMeaning, word.generalMeaning,
                    word.sentence, word.source, word.status.rawValue, word.leechCount,
                    word.createdAt.timeIntervalSince1970, word.needsDefinition ? 1 : 0,
                    relatedJSON,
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
            return try rows.map { row -> (Word, Card) in
                let json: String = row["cardJson"]
                return (Self.word(from: row), try Self.card(fromJSON: json))
            }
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
    /// 同时间戳时按 id DESC 次级排序，保证插入先后稳定可复现。
    public func recentRatings(wordId: Int64, limit: Int) throws -> [Int] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT rating FROM review_log WHERE wordId = ? ORDER BY reviewedAt DESC, id DESC LIMIT ?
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

    /// 词库列表用：单词 + 下次复习时间（无 card 行时退回 createdAt）。
    public func allWordsWithDue() throws -> [(Word, Date)] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT word.*, card.dueAt AS dueAt FROM word
                LEFT JOIN card ON card.wordId = word.id
                ORDER BY word.createdAt DESC
                """)
            return rows.map { row in
                let word = Self.word(from: row)
                let dueRaw: Double? = row["dueAt"]
                let due = dueRaw.map { Date(timeIntervalSince1970: $0) } ?? word.createdAt
                return (word, due)
            }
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

    public func updateDefinition(
        wordId: Int64, phonetic: String, pos: String,
        contextMeaning: String, generalMeaning: String,
        relatedForms: [RelatedForm] = []
    ) throws {
        try dbQueue.write { db in
            let term = try String.fetchOne(db, sql: "SELECT term FROM word WHERE id = ?", arguments: [wordId]) ?? ""
            let relatedJSON = RelatedForms.encodeJSON(
                RelatedForms.sanitize(relatedForms, primaryTerm: term)
            )
            try db.execute(sql: """
                UPDATE word SET phonetic = ?, pos = ?, contextMeaning = ?, generalMeaning = ?, needsDefinition = 0, relatedForms = ? WHERE id = ?
                """, arguments: [phonetic, pos, contextMeaning, generalMeaning, relatedJSON, wordId])
        }
    }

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
}

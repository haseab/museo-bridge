import Foundation
import SQLite3

/// Durable raw readings, isolated from the main actor. Queries aggregate only the requested page.
actor BatteryArchive {
    private let url: URL
    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Museo Bridge/BatteryHistory.sqlite3")
    }
    deinit { if let db { sqlite3_close(db) } }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    private func failure(_ operation: String) -> Failure {
        Failure(message: "\(operation): \(db.map { String(cString: sqlite3_errmsg($0)) } ?? "database unavailable")")
    }
    private func open() throws {
        guard db == nil else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open battery archive"
            if let handle { sqlite3_close(handle) }
            throw Failure(message: message)
        }
        db = handle
        sqlite3_busy_timeout(handle, 1500)
        do {
            try execute("PRAGMA journal_mode=WAL")
            try execute("CREATE TABLE IF NOT EXISTS readings (ring TEXT NOT NULL, stamp REAL NOT NULL, percent INTEGER NOT NULL CHECK(percent BETWEEN 0 AND 100), charging INTEGER NOT NULL, session TEXT NOT NULL, PRIMARY KEY(ring,stamp)) WITHOUT ROWID")
            try execute("CREATE TABLE IF NOT EXISTS metadata (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)")
        } catch {
            sqlite3_close(handle); db = nil
            throw error
        }
    }
    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure("Battery archive") }
    }
    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure("Battery query") }
        return statement
    }
    private func text(_ value: String, _ index: Int32, _ statement: OpaquePointer) {
        sqlite3_bind_text(statement, index, value, -1, transient)
    }
    private func string(_ statement: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }
    private func insert(_ reading: BatteryHistory.Reading, ringID: UUID, statement: OpaquePointer) throws {
        guard reading.at.timeIntervalSince1970.isFinite, reading.at.timeIntervalSince1970 >= 0,
              (0...100).contains(reading.percent) else { throw Failure(message: "Invalid battery reading") }
        sqlite3_reset(statement); sqlite3_clear_bindings(statement)
        text(ringID.uuidString, 1, statement)
        sqlite3_bind_double(statement, 2, reading.at.timeIntervalSince1970)
        sqlite3_bind_int(statement, 3, Int32(reading.percent))
        sqlite3_bind_int(statement, 4, reading.charging ? 1 : 0)
        text(reading.session.uuidString, 5, statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw failure("Saving battery reading") }
    }
    private static let insertSQL = "INSERT OR IGNORE INTO readings(ring,stamp,percent,charging,session) VALUES(?,?,?,?,?)"

    func append(ringID: UUID, reading: BatteryHistory.Reading) throws {
        try open()
        let statement = try prepare(Self.insertSQL); defer { sqlite3_finalize(statement) }
        try insert(reading, ringID: ringID, statement: statement)
    }

    /// Import the retained legacy history transactionally once; keep the original defaults as a backup.
    func migrate(_ history: BatteryHistory) throws {
        guard let ringID = history.ringID, !history.readings.isEmpty else { return }
        try open()
        let key = "legacy.v1.\(ringID.uuidString)"
        let check = try prepare("SELECT 1 FROM metadata WHERE key=?")
        text(key, 1, check)
        let result = sqlite3_step(check); sqlite3_finalize(check)
        if result == SQLITE_ROW { return }
        guard result == SQLITE_DONE else { throw failure("Checking battery migration") }
        try execute("BEGIN IMMEDIATE")
        do {
            let insert = try prepare(Self.insertSQL); defer { sqlite3_finalize(insert) }
            for reading in history.readings { try self.insert(reading, ringID: ringID, statement: insert) }
            let mark = try prepare("INSERT INTO metadata(key,value) VALUES(?,'done')"); defer { sqlite3_finalize(mark) }
            text(key, 1, mark)
            guard sqlite3_step(mark) == SQLITE_DONE else { throw failure("Marking battery migration") }
            try execute("COMMIT")
        } catch { try? execute("ROLLBACK"); throw error }
    }

    private func bounds(for ringID: UUID) throws -> ClosedRange<Date>? {
        func edge(_ order: String) throws -> Date? {
            let statement = try prepare("SELECT stamp FROM readings WHERE ring=? ORDER BY stamp \(order) LIMIT 1")
            defer { sqlite3_finalize(statement) }
            text(ringID.uuidString, 1, statement)
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return nil }
            guard result == SQLITE_ROW else { throw failure("Reading battery history bounds") }
            return Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
        }
        guard let first = try edge("ASC"), let last = try edge("DESC") else { return nil }
        return first...last
    }

    func recent(for ringID: UUID, now: Date) throws -> [BatteryHistory.Reading] {
        try open()
        let statement = try prepare("SELECT stamp,percent,charging,session FROM readings WHERE ring=? AND stamp>=? AND stamp<=? ORDER BY stamp DESC LIMIT 1440")
        defer { sqlite3_finalize(statement) }
        text(ringID.uuidString, 1, statement)
        sqlite3_bind_double(statement, 2, now.addingTimeInterval(-BatteryHistory.retention).timeIntervalSince1970)
        sqlite3_bind_double(statement, 3, now.timeIntervalSince1970)
        var readings: [BatteryHistory.Reading] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else { throw failure("Loading recent battery readings") }
            guard let session = UUID(uuidString: string(statement, 3)) else { continue }
            readings.append(.init(at: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)),
                                  percent: Int(sqlite3_column_int(statement, 1)), charging: sqlite3_column_int(statement, 2) != 0, session: session))
        }
        return readings.reversed()
    }

    func page(for ringID: UUID, interval: BatteryInterval, visibleStart: Date?, now: Date) throws -> BatteryArchivePage {
        try open()
        let bounds = try self.bounds(for: ringID)
        let duration = interval.visibleDuration
        let newest = interval.floor(bounds?.upperBound ?? now).addingTimeInterval(interval.seconds)
        let first = interval.floor(bounds?.lowerBound ?? now)
        let desired = visibleStart ?? max(first, newest.addingTimeInterval(-duration))
        // A viewport plus one viewport of prefetch on each side. Memory does not grow with scrolling.
        let lower = interval.floor(max(first, desired.addingTimeInterval(-duration)))
        let upper = interval.floor(desired.addingTimeInterval(duration * 2)).addingTimeInterval(interval.seconds)
        let range = lower..<max(upper, lower.addingTimeInterval(interval.seconds))
        let statement = try prepare("""
            WITH samples AS (
              SELECT stamp,percent,charging,session,
                LAG(stamp) OVER (ORDER BY stamp) AS previous_stamp,
                LAG(session) OVER (ORDER BY stamp) AS previous_session
              FROM readings WHERE ring=? AND stamp>=? AND stamp<?
            )
            SELECT CAST(stamp / ? AS INTEGER) * ?, AVG(percent), MIN(percent), MAX(percent), COUNT(*),
                   MIN(stamp), MAX(stamp), MIN(charging), MAX(charging), MIN(session),
                   SUM(CASE WHEN previous_stamp IS NOT NULL AND
                       (stamp-previous_stamp>180 OR session<>previous_session) THEN 1 ELSE 0 END)
            FROM samples GROUP BY 1 ORDER BY 1
            """)
        defer { sqlite3_finalize(statement) }
        text(ringID.uuidString, 1, statement)
        sqlite3_bind_double(statement, 2, range.lowerBound.timeIntervalSince1970)
        sqlite3_bind_double(statement, 3, range.upperBound.timeIntervalSince1970)
        sqlite3_bind_double(statement, 4, interval.seconds)
        sqlite3_bind_double(statement, 5, interval.seconds)
        var buckets: [BatteryBucket] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else { throw failure("Loading battery history page") }
            let low = sqlite3_column_int(statement, 7), high = sqlite3_column_int(statement, 8)
            let state: BatteryBucket.ChargeState = low != high ? .mixed : (high != 0 ? .charging : .notCharging)
            buckets.append(.init(start: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)),
                                 average: sqlite3_column_double(statement, 1), minimum: Int(sqlite3_column_int(statement, 2)),
                                 maximum: Int(sqlite3_column_int(statement, 3)), count: Int(sqlite3_column_int(statement, 4)),
                                 firstAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                                 lastAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 6)), state: state,
                                 hasBreak: sqlite3_column_int(statement, 10) > 0, session: string(statement, 9)))
        }
        return BatteryArchivePage(bounds: bounds, loadedRange: range, buckets: buckets)
    }
}

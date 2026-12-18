import Foundation
import SQLite3

// Keep the C API and ownership of statements out of the board model.
final class SQLite {
    struct Failure: Error {
        let message: String
    }

    private let handle: OpaquePointer

    init(_ url: URL, create: Bool = false) throws {
        var connection: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | (create ? SQLITE_OPEN_CREATE : 0)
        let result = sqlite3_open_v2(url.path, &connection, flags, nil)
        guard result == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw Failure(message: "Cannot open board database")
        }
        handle = connection
        sqlite3_busy_timeout(handle, 1000)
        try execute("PRAGMA foreign_keys=ON; PRAGMA trusted_schema=OFF; PRAGMA synchronous=FULL")
    }

    deinit { sqlite3_close_v2(handle) }

    fileprivate var failure: Failure { Failure(message: String(cString: sqlite3_errmsg(handle))) }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure }
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func statement(_ sql: String) throws -> Statement {
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &pointer, nil) == SQLITE_OK, let pointer else {
            throw failure
        }
        return Statement(self, pointer)
    }

    final class Statement {
        private let db: SQLite
        private let stmt: OpaquePointer
        fileprivate init(_ db: SQLite, _ stmt: OpaquePointer) {
            self.db = db
            self.stmt = stmt
        }
        deinit { sqlite3_finalize(stmt) }

        func run(_ values: Any?...) throws {
            guard values.count == sqlite3_bind_parameter_count(stmt) else { throw db.failure }
            defer { sqlite3_reset(stmt) }
            for (offset, value) in values.enumerated() {
                let i = Int32(offset + 1)
                let code: Int32
                switch value {
                case nil: code = sqlite3_bind_null(stmt, i)
                case let s as String:
                    code = sqlite3_bind_text(stmt, i, s, Int32(s.utf8.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                case let n as Double: code = sqlite3_bind_double(stmt, i, n)
                case let n as Int: code = sqlite3_bind_int64(stmt, i, Int64(n))
                case let n as Int64: code = sqlite3_bind_int64(stmt, i, n)
                case let b as Bool: code = sqlite3_bind_int(stmt, i, b ? 1 : 0)
                default: throw Failure(message: "Unsupported SQL value")
                }
                guard code == SQLITE_OK else { throw db.failure }
            }
            guard try !next() else { throw db.failure }
        }

        func next() throws -> Bool {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: return true
            case SQLITE_DONE: return false
            default: throw db.failure
            }
        }

        func string(_ i: Int32) -> String? {
            guard let p = sqlite3_column_text(stmt, i) else { return nil }
            return String(decoding: UnsafeBufferPointer(start: p, count: Int(sqlite3_column_bytes(stmt, i))), as: UTF8.self)
        }
        func number(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
        func integer(_ i: Int32) -> Int64? {
            sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, i)
        }
        func flag(_ i: Int32) -> Bool? { integer(i).map { $0 != 0 } }
    }
}

import Foundation
import SQLite3

/// A value bound to or read from a SQL statement.
public enum SQLValue: Equatable {
    case int(Int64)
    case text(String)
    case null

    static func int(_ v: Int) -> SQLValue { .int(Int64(v)) }
    static func optionalInt(_ v: Int64?) -> SQLValue { v.map { .int($0) } ?? .null }
}

public struct DatabaseError: Error, LocalizedError, Equatable {
    public let code: Int32
    public let message: String
    public var errorDescription: String? { message }
}

/// One row of a query result. Columns are read by position.
public struct Row {
    fileprivate let stmt: OpaquePointer

    public func int(_ i: Int32) -> Int64 { sqlite3_column_int64(stmt, i) }

    public func optionalInt(_ i: Int32) -> Int64? {
        sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, i)
    }

    public func text(_ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: c)
    }

    public func optionalText(_ i: Int32) -> String? {
        sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : text(i)
    }
}

/// A single SQLite connection. Not thread-safe: use it from one thread (the app
/// uses it only from the main actor).
public final class Database {
    private let handle: OpaquePointer

    /// Opens (creating if needed) the database at `path`. Pass ":memory:" for a
    /// throwaway in-memory database.
    public init(path: String) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open database"
            if let db { sqlite3_close(db) }
            throw DatabaseError(code: rc, message: message)
        }
        handle = db
        sqlite3_busy_timeout(handle, 5000)
        try execute("PRAGMA foreign_keys = ON")
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    private func error(_ rc: Int32) -> DatabaseError {
        DatabaseError(code: rc, message: String(cString: sqlite3_errmsg(handle)))
    }

    /// Runs one or more statements with no parameters and no results.
    public func execute(_ sql: String) throws {
        let rc = sqlite3_exec(handle, sql, nil, nil, nil)
        guard rc == SQLITE_OK else { throw error(rc) }
    }

    private func prepare(_ sql: String, _ params: [SQLValue]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else { throw error(rc) }
        // SQLITE_TRANSIENT: SQLite copies the string before this call returns.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in params.enumerated() {
            let i = Int32(index + 1)
            let bindRC: Int32
            switch value {
            case .int(let v): bindRC = sqlite3_bind_int64(stmt, i, v)
            case .text(let v): bindRC = sqlite3_bind_text(stmt, i, v, -1, transient)
            case .null: bindRC = sqlite3_bind_null(stmt, i)
            }
            guard bindRC == SQLITE_OK else {
                sqlite3_finalize(stmt)
                throw error(bindRC)
            }
        }
        return stmt
    }

    /// Runs a statement that returns no rows. Returns the number of rows changed.
    @discardableResult
    public func run(_ sql: String, _ params: [SQLValue] = []) throws -> Int {
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw error(rc) }
        return Int(sqlite3_changes(handle))
    }

    /// Runs an INSERT and returns the new row's id.
    public func insert(_ sql: String, _ params: [SQLValue]) throws -> Int64 {
        try run(sql, params)
        return sqlite3_last_insert_rowid(handle)
    }

    public func query<T>(_ sql: String, _ params: [SQLValue] = [], _ map: (Row) throws -> T) throws -> [T] {
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw error(rc) }
            out.append(try map(Row(stmt: stmt)))
        }
        return out
    }

    public func queryOne<T>(_ sql: String, _ params: [SQLValue] = [], _ map: (Row) throws -> T) throws -> T? {
        try query(sql, params, map).first
    }

    /// Runs `body` in a transaction: committed if it returns, rolled back if it throws.
    public func transaction<T>(_ body: () throws -> T) throws -> T {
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

    /// Writes a consistent copy of the whole database to `path` (overwriting it),
    /// using SQLite's online backup API.
    public func backup(to path: String) throws {
        var dest: OpaquePointer?
        let rc = sqlite3_open_v2(path, &dest, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard rc == SQLITE_OK, let dest else {
            if let dest { sqlite3_close(dest) }
            throw DatabaseError(code: rc, message: "cannot create backup file at \(path)")
        }
        defer { sqlite3_close(dest) }
        guard let backup = sqlite3_backup_init(dest, "main", handle, "main") else {
            throw DatabaseError(code: sqlite3_errcode(dest), message: String(cString: sqlite3_errmsg(dest)))
        }
        let stepRC = sqlite3_backup_step(backup, -1)
        let finishRC = sqlite3_backup_finish(backup)
        guard stepRC == SQLITE_DONE, finishRC == SQLITE_OK else {
            throw DatabaseError(code: stepRC, message: String(cString: sqlite3_errmsg(dest)))
        }
    }

    public var userVersion: Int {
        get { (try? queryOne("PRAGMA user_version") { Int($0.int(0)) }) ?? 0 }
    }

    func setUserVersion(_ v: Int) throws {
        try execute("PRAGMA user_version = \(v)")
    }
}

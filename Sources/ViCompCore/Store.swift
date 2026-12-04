import Foundation

public enum StoreError: Error, LocalizedError, Equatable {
    case noUninvoicedSessions
    case sessionLocked
    case notFound

    public var errorDescription: String? {
        switch self {
        case .noUninvoicedSessions: return "That client has no uninvoiced sessions."
        case .sessionLocked: return "This session is on an invoice and can't be changed. Delete the invoice first to release it."
        case .notFound: return "That record no longer exists."
        }
    }
}

/// All reads and writes of ViComp's data, backed by one local SQLite file.
public final class Store {
    public let db: Database
    private let now: () -> Date

    /// Opens the database at `path` (":memory:" for tests) and brings its schema
    /// up to date.
    public init(path: String, now: @escaping () -> Date = Date.init) throws {
        db = try Database(path: path)
        self.now = now
        try Schema.migrate(db)
    }

    private var timestamp: SQLValue { .int(Int64(now().timeIntervalSince1970)) }

    private static func date(_ seconds: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    // MARK: Counties

    private static let countyColumns =
        "id, name, contact_name, address, city, state, zip, phone, email, created_at, rate_cents, session_minutes, cpt_code"

    private static func county(_ r: Row) -> County {
        var c = County()
        c.id = r.int(0); c.name = r.text(1); c.contactName = r.text(2); c.address = r.text(3)
        c.city = r.text(4); c.state = r.text(5); c.zip = r.text(6); c.phone = r.text(7)
        c.email = r.text(8); c.createdAt = date(r.int(9))
        c.rateCents = r.optionalInt(10).map(Int.init); c.sessionMinutes = r.optionalInt(11).map(Int.init)
        c.cptCode = r.text(12)
        return c
    }

    public func counties() throws -> [County] {
        try db.query("SELECT \(Self.countyColumns) FROM counties ORDER BY name COLLATE NOCASE", [], Self.county)
    }

    public func county(_ id: Int64) throws -> County? {
        try db.queryOne("SELECT \(Self.countyColumns) FROM counties WHERE id = ?", [.int(id)], Self.county)
    }

    /// Inserts when `county.id` is 0, otherwise updates. Returns the id.
    @discardableResult
    public func save(_ c: County) throws -> Int64 {
        let fields: [SQLValue] = [.text(c.name), .text(c.contactName), .text(c.address), .text(c.city),
                                  .text(c.state), .text(c.zip), .text(c.phone), .text(c.email),
                                  .optionalInt(c.rateCents.map(Int64.init)),
                                  .optionalInt(c.sessionMinutes.map(Int64.init)),
                                  .text(c.cptCode.trimmingCharacters(in: .whitespaces))]
        if c.id == 0 {
            return try db.insert("""
                INSERT INTO counties (name, contact_name, address, city, state, zip, phone, email,
                    rate_cents, session_minutes, cpt_code, created_at)
                VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
                """, fields + [timestamp])
        }
        try db.run("""
            UPDATE counties SET name=?, contact_name=?, address=?, city=?, state=?, zip=?, phone=?, email=?,
                rate_cents=?, session_minutes=?, cpt_code=?
            WHERE id=?
            """, fields + [.int(c.id)])
        return c.id
    }

    public func deleteCounty(_ id: Int64) throws {
        try db.run("DELETE FROM counties WHERE id = ?", [.int(id)])
    }

    // MARK: Clinicians

    private static let clinicianColumns =
        "id, first_name, last_name, credentials, npi, tax_id, address, city, state, zip, phone, email, created_at"

    private static func clinician(_ r: Row) -> Clinician {
        var c = Clinician()
        c.id = r.int(0); c.firstName = r.text(1); c.lastName = r.text(2); c.credentials = r.text(3)
        c.npi = r.text(4); c.taxID = r.text(5); c.address = r.text(6); c.city = r.text(7)
        c.state = r.text(8); c.zip = r.text(9); c.phone = r.text(10); c.email = r.text(11)
        c.createdAt = date(r.int(12))
        return c
    }

    public func clinicians() throws -> [Clinician] {
        try db.query("""
            SELECT \(Self.clinicianColumns) FROM clinicians
            ORDER BY last_name COLLATE NOCASE, first_name COLLATE NOCASE
            """, [], Self.clinician)
    }

    public func clinician(_ id: Int64) throws -> Clinician? {
        try db.queryOne("SELECT \(Self.clinicianColumns) FROM clinicians WHERE id = ?", [.int(id)], Self.clinician)
    }

    @discardableResult
    public func save(_ c: Clinician) throws -> Int64 {
        let fields: [SQLValue] = [.text(c.firstName), .text(c.lastName), .text(c.credentials), .text(c.npi),
                                  .text(c.taxID), .text(c.address), .text(c.city), .text(c.state),
                                  .text(c.zip), .text(c.phone), .text(c.email)]
        if c.id == 0 {
            return try db.insert("""
                INSERT INTO clinicians (first_name, last_name, credentials, npi, tax_id, address, city,
                    state, zip, phone, email, created_at)
                VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
                """, fields + [timestamp])
        }
        try db.run("""
            UPDATE clinicians SET first_name=?, last_name=?, credentials=?, npi=?, tax_id=?, address=?,
                city=?, state=?, zip=?, phone=?, email=?
            WHERE id=?
            """, fields + [.int(c.id)])
        return c.id
    }

    public func deleteClinician(_ id: Int64) throws {
        try db.run("DELETE FROM clinicians WHERE id = ?", [.int(id)])
    }

    // MARK: Clients

    // Soft-deleted clients are left out of every read. Append further
    // conditions with " AND ...".
    private static let clientSelect = """
        SELECT cl.id, cl.first_name, cl.last_name, cl.date_of_birth, cl.county_id, cl.clinician_id,
            cl.claim_number, cl.notes, cl.created_at,
            COALESCE(co.name, ''),
            COALESCE(cli.first_name || ' ' || cli.last_name, ''),
            cl.archived_at
        FROM clients cl
        LEFT JOIN counties co ON co.id = cl.county_id
        LEFT JOIN clinicians cli ON cli.id = cl.clinician_id
        WHERE cl.deleted_at IS NULL
        """

    private static let clientOrder = " ORDER BY cl.last_name COLLATE NOCASE, cl.first_name COLLATE NOCASE"

    private static func client(_ r: Row) -> Client {
        var c = Client()
        c.id = r.int(0); c.firstName = r.text(1); c.lastName = r.text(2)
        c.dateOfBirth = r.optionalText(3).flatMap(LocalDate.init(string:))
        c.countyID = r.optionalInt(4); c.clinicianID = r.optionalInt(5)
        c.claimNumber = r.text(6); c.notes = r.text(7); c.createdAt = date(r.int(8))
        c.countyName = r.text(9); c.clinicianName = r.text(10)
        c.archivedAt = r.optionalInt(11).map(date)
        return c
    }

    /// Every client not deleted, archived ones included.
    public func clients() throws -> [Client] {
        try db.query(Self.clientSelect + Self.clientOrder, [], Self.client)
    }

    public func clients(clinicianID: Int64) throws -> [Client] {
        try db.query(Self.clientSelect + " AND cl.clinician_id = ?" + Self.clientOrder,
                     [.int(clinicianID)], Self.client)
    }

    public func client(_ id: Int64) throws -> Client? {
        try db.queryOne(Self.clientSelect + " AND cl.id = ?", [.int(id)], Self.client)
    }

    @discardableResult
    public func save(_ c: Client) throws -> Int64 {
        let fields: [SQLValue] = [.text(c.firstName), .text(c.lastName),
                                  c.dateOfBirth.map { .text($0.description) } ?? .null,
                                  .optionalInt(c.countyID), .optionalInt(c.clinicianID),
                                  .text(c.claimNumber), .text(c.notes)]
        if c.id == 0 {
            return try db.insert("""
                INSERT INTO clients (first_name, last_name, date_of_birth, county_id, clinician_id,
                    claim_number, notes, created_at)
                VALUES (?,?,?,?,?,?,?,?)
                """, fields + [timestamp])
        }
        try db.run("""
            UPDATE clients SET first_name=?, last_name=?, date_of_birth=?, county_id=?, clinician_id=?,
                claim_number=?, notes=?
            WHERE id=?
            """, fields + [.int(c.id)])
        return c.id
    }

    /// Soft delete: stamps deleted_at. The client, their sessions and their
    /// invoices then drop out of every list and total, but stay in the file.
    public func deleteClient(_ id: Int64) throws {
        try db.run("UPDATE clients SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL", [timestamp, .int(id)])
    }

    /// Archived clients stay in the client list but leave the pickers.
    public func setArchived(_ archived: Bool, clientID: Int64) throws {
        if archived {
            try db.run("UPDATE clients SET archived_at = COALESCE(archived_at, ?) WHERE id = ?",
                       [timestamp, .int(clientID)])
        } else {
            try db.run("UPDATE clients SET archived_at = NULL WHERE id = ?", [.int(clientID)])
        }
    }

    // MARK: Sessions

    // Sessions of soft-deleted clients are left out. Append further conditions
    // with " AND ...".
    private static let sessionSelect = """
        SELECT s.id, s.client_id, s.session_date, s.duration_minutes, s.amount_cents, s.cpt_code,
            s.notes, s.invoice_id, s.created_at,
            c.first_name || ' ' || c.last_name,
            COALESCE(i.invoice_number, ''),
            s.wont_bill_at
        FROM sessions s
        JOIN clients c ON c.id = s.client_id
        LEFT JOIN invoices i ON i.id = s.invoice_id
        WHERE c.deleted_at IS NULL
        """

    private static func session(_ r: Row) -> Session {
        var s = Session()
        s.id = r.int(0); s.clientID = r.int(1)
        s.date = LocalDate(string: r.text(2)) ?? LocalDate(year: 1970, month: 1, day: 1)
        s.durationMinutes = Int(r.int(3)); s.amountCents = Int(r.int(4)); s.cptCode = r.text(5)
        s.notes = r.text(6); s.invoiceID = r.optionalInt(7); s.createdAt = date(r.int(8))
        s.clientName = r.text(9); s.invoiceNumber = r.text(10)
        s.wontBillAt = r.optionalInt(11).map(date)
        return s
    }

    public func sessions() throws -> [Session] {
        try db.query(Self.sessionSelect + " ORDER BY s.session_date DESC, s.id DESC", [], Self.session)
    }

    /// Sessions that a new invoice for this client would include: not yet
    /// invoiced and not marked won't-bill.
    public func uninvoicedSessions(clientID: Int64) throws -> [Session] {
        try db.query(Self.sessionSelect + """
             AND s.client_id = ? AND s.invoice_id IS NULL AND s.wont_bill_at IS NULL
             ORDER BY s.session_date, s.id
            """, [.int(clientID)], Self.session)
    }

    public func sessions(invoiceID: Int64) throws -> [Session] {
        try db.query(Self.sessionSelect + " AND s.invoice_id = ? ORDER BY s.session_date, s.id",
                     [.int(invoiceID)], Self.session)
    }

    public func session(_ id: Int64) throws -> Session? {
        try db.queryOne(Self.sessionSelect + " AND s.id = ?", [.int(id)], Self.session)
    }

    /// A new session for the form, dated today. Minutes, rate and CPT code come
    /// from the client's county where it sets them, otherwise from Settings.
    public func newSession(clientID: Int64 = 0) throws -> Session {
        let st = try settings()
        var s = Session()
        s.clientID = clientID
        s.durationMinutes = st.defaultSessionMinutes
        s.amountCents = st.defaultSessionRateCents
        s.cptCode = st.defaultCPTCode
        if clientID != 0, let countyID = try client(clientID)?.countyID, let county = try county(countyID) {
            if let minutes = county.sessionMinutes { s.durationMinutes = minutes }
            if let cents = county.rateCents { s.amountCents = cents }
            if !county.cptCode.isEmpty { s.cptCode = county.cptCode }
        }
        return s
    }

    /// Refuses to change a session that is already on an invoice.
    @discardableResult
    public func save(_ s: Session) throws -> Int64 {
        let cpt = s.cptCode.trimmingCharacters(in: .whitespaces)
        let fields: [SQLValue] = [.int(s.clientID), .text(s.date.description), .int(s.durationMinutes),
                                  .int(s.amountCents), .text(cpt.isEmpty ? Settings.fallbackCPTCode : cpt),
                                  .text(s.notes)]
        if s.id == 0 {
            return try db.insert("""
                INSERT INTO sessions (client_id, session_date, duration_minutes, amount_cents, cpt_code,
                    notes, created_at)
                VALUES (?,?,?,?,?,?,?)
                """, fields + [timestamp])
        }
        let changed = try db.run("""
            UPDATE sessions SET client_id=?, session_date=?, duration_minutes=?, amount_cents=?,
                cpt_code=?, notes=?
            WHERE id=? AND invoice_id IS NULL
            """, fields + [.int(s.id)])
        if changed == 0 { throw StoreError.sessionLocked }
        return s.id
    }

    public func deleteSession(_ id: Int64) throws {
        let changed = try db.run("DELETE FROM sessions WHERE id = ? AND invoice_id IS NULL", [.int(id)])
        if changed == 0 { throw StoreError.sessionLocked }
    }

    /// Marks an uninvoiced session as one that will never be billed (or undoes
    /// that). Won't-bill sessions stay off invoices and out of the unbilled total.
    public func setWontBill(_ wontBill: Bool, sessionID: Int64) throws {
        let changed = try db.run("""
            UPDATE sessions SET wont_bill_at = \(wontBill ? "COALESCE(wont_bill_at, ?)" : "NULL")
            WHERE id = ? AND invoice_id IS NULL
            """, (wontBill ? [timestamp] : []) + [.int(sessionID)])
        if changed == 0 { throw StoreError.sessionLocked }
    }

    // MARK: Invoices

    // Soft-deleted invoices, and those of soft-deleted clients, are left out.
    // Append further conditions with " AND ...".
    private static let invoiceSelect = """
        SELECT i.id, i.client_id, i.invoice_number, i.status, i.total_cents, i.created_at,
            c.first_name || ' ' || c.last_name, i.invoice_date
        FROM invoices i
        JOIN clients c ON c.id = i.client_id
        WHERE i.deleted_at IS NULL AND c.deleted_at IS NULL
        """

    private static func invoice(_ r: Row) -> Invoice {
        var i = Invoice()
        i.id = r.int(0); i.clientID = r.int(1); i.number = r.text(2)
        i.status = InvoiceStatus(rawValue: r.text(3)) ?? .draft
        i.totalCents = Int(r.int(4)); i.createdAt = date(r.int(5)); i.clientName = r.text(6)
        i.date = r.optionalText(7).flatMap(LocalDate.init(string:)) ?? LocalDate(i.createdAt)
        return i
    }

    public func invoices() throws -> [Invoice] {
        try db.query(Self.invoiceSelect + " ORDER BY i.created_at DESC, i.id DESC", [], Self.invoice)
    }

    public func invoice(_ id: Int64) throws -> Invoice? {
        try db.queryOne(Self.invoiceSelect + " AND i.id = ?", [.int(id)], Self.invoice)
    }

    public static let firstInvoiceNumber = 1000

    /// Rolls every uninvoiced session for the client into a new invoice and
    /// stamps those sessions with it, all in one transaction. Invoice numbers
    /// count up from 1000 and are never reused, even after a delete. Returns
    /// the new id.
    public func createInvoice(clientID: Int64) throws -> Int64 {
        try db.transaction {
            let sessions = try uninvoicedSessions(clientID: clientID)
            guard !sessions.isEmpty else { throw StoreError.noUninvoicedSessions }
            let total = sessions.reduce(0) { $0 + $1.amountCents }

            // BEGIN IMMEDIATE holds the write lock, so read-then-bump is atomic.
            let number = try db.queryOne("SELECT next_invoice_number FROM settings WHERE id = 1") { $0.int(0) }
                ?? Int64(Self.firstInvoiceNumber)
            try db.run("UPDATE settings SET next_invoice_number = ? WHERE id = 1", [.int(number + 1)])

            let invoiceID = try db.insert("""
                INSERT INTO invoices (client_id, invoice_number, status, total_cents, created_at, invoice_date)
                VALUES (?, ?, 'draft', ?, ?, ?)
                """, [.int(clientID), .text(String(number)), .int(total), timestamp,
                      .text(LocalDate(now()).description)])
            let stamped = try db.run("""
                UPDATE sessions SET invoice_id = ?
                WHERE client_id = ? AND invoice_id IS NULL AND wont_bill_at IS NULL
                """, [.int(invoiceID), .int(clientID)])
            precondition(stamped == sessions.count, "session count changed inside a transaction")
            return invoiceID
        }
    }

    public func setStatus(_ status: InvoiceStatus, invoiceID: Int64) throws {
        try db.run("UPDATE invoices SET status = ? WHERE id = ?", [.text(status.rawValue), .int(invoiceID)])
    }

    public func setDate(_ date: LocalDate, invoiceID: Int64) throws {
        try db.run("UPDATE invoices SET invoice_date = ? WHERE id = ?", [.text(date.description), .int(invoiceID)])
    }

    /// Soft delete: stamps deleted_at and releases the invoice's sessions,
    /// which become unbilled (and editable) again.
    public func deleteInvoice(_ id: Int64) throws {
        try db.transaction {
            try db.run("UPDATE invoices SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL", [timestamp, .int(id)])
            try db.run("UPDATE sessions SET invoice_id = NULL WHERE invoice_id = ?", [.int(id)])
        }
    }

    public func invoiceDetail(_ id: Int64) throws -> InvoiceDetail {
        guard let invoice = try invoice(id), let client = try client(invoice.clientID) else {
            throw StoreError.notFound
        }
        let county = try client.countyID.flatMap { try self.county($0) }
        let clinician = try client.clinicianID.flatMap { try self.clinician($0) }
        let st = try settings()
        return InvoiceDetail(
            invoice: invoice, client: client, county: county, clinician: clinician,
            sessions: try sessions(invoiceID: id), settings: st,
            from: FromParty(clinician: clinician, settings: st))
    }

    // MARK: Settings

    public func settings() throws -> Settings {
        let row = try db.queryOne("""
            SELECT make_checks_payable_to, default_session_rate_cents, default_session_minutes,
                default_cpt_code, practice_name, address, city, state, zip, phone, email, tax_id, npi
            FROM settings WHERE id = 1
            """) { r -> Settings in
            var s = Settings()
            s.makeChecksPayableTo = r.text(0); s.defaultSessionRateCents = Int(r.int(1))
            s.defaultSessionMinutes = Int(r.int(2)); s.defaultCPTCode = r.text(3)
            s.practiceName = r.text(4); s.address = r.text(5); s.city = r.text(6); s.state = r.text(7)
            s.zip = r.text(8); s.phone = r.text(9); s.email = r.text(10); s.taxID = r.text(11)
            s.npi = r.text(12)
            return s
        }
        return row ?? Settings()
    }

    public func save(_ s: Settings) throws {
        let cpt = s.defaultCPTCode.trimmingCharacters(in: .whitespaces)
        try db.run("""
            INSERT INTO settings (id, make_checks_payable_to, default_session_rate_cents,
                default_session_minutes, default_cpt_code, practice_name, address, city, state, zip,
                phone, email, tax_id, npi)
            VALUES (1,?,?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT (id) DO UPDATE SET
                make_checks_payable_to = excluded.make_checks_payable_to,
                default_session_rate_cents = excluded.default_session_rate_cents,
                default_session_minutes = excluded.default_session_minutes,
                default_cpt_code = excluded.default_cpt_code,
                practice_name = excluded.practice_name, address = excluded.address,
                city = excluded.city, state = excluded.state, zip = excluded.zip,
                phone = excluded.phone, email = excluded.email, tax_id = excluded.tax_id,
                npi = excluded.npi
            """, [.text(s.makeChecksPayableTo), .int(s.defaultSessionRateCents), .int(s.defaultSessionMinutes),
                  .text(cpt.isEmpty ? Settings.fallbackCPTCode : cpt), .text(s.practiceName),
                  .text(s.address), .text(s.city), .text(s.state), .text(s.zip), .text(s.phone),
                  .text(s.email), .text(s.taxID), .text(s.npi)])
    }

    // MARK: Overview

    public struct Summary: Equatable {
        public var uninvoicedSessions = 0
        public var uninvoicedCents = 0
        public var outstandingInvoices = 0  // draft or sent
        public var outstandingCents = 0
        public var paidCents = 0

        public init() {}

        init(uninvoicedSessions: Int, uninvoicedCents: Int, outstandingInvoices: Int, outstandingCents: Int, paidCents: Int) {
            self.uninvoicedSessions = uninvoicedSessions
            self.uninvoicedCents = uninvoicedCents
            self.outstandingInvoices = outstandingInvoices
            self.outstandingCents = outstandingCents
            self.paidCents = paidCents
        }
    }

    public func summary() throws -> Summary {
        var s = Summary()
        _ = try db.queryOne("""
            SELECT COUNT(*), COALESCE(SUM(s.amount_cents), 0)
            FROM sessions s JOIN clients c ON c.id = s.client_id
            WHERE s.invoice_id IS NULL AND s.wont_bill_at IS NULL AND c.deleted_at IS NULL
            """) { r in s.uninvoicedSessions = Int(r.int(0)); s.uninvoicedCents = Int(r.int(1)) }
        _ = try db.queryOne("""
            SELECT
                COALESCE(SUM(CASE WHEN i.status != 'paid' THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN i.status != 'paid' THEN i.total_cents ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN i.status = 'paid' THEN i.total_cents ELSE 0 END), 0)
            FROM invoices i JOIN clients c ON c.id = i.client_id
            WHERE i.deleted_at IS NULL AND c.deleted_at IS NULL
            """) { r in
            s.outstandingInvoices = Int(r.int(0)); s.outstandingCents = Int(r.int(1)); s.paidCents = Int(r.int(2))
        }
        return s
    }
}

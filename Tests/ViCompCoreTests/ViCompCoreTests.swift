import Foundation
import XCTest
@testable import ViCompCore

final class StoreTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_750_000_000)
    private var store: Store!

    override func setUpWithError() throws {
        store = try Store(path: ":memory:", now: { [unowned self] in self.clock })
    }

    private func makeClient(county: Int64? = nil, clinician: Int64? = nil) throws -> Int64 {
        var c = Client()
        c.firstName = "Ana"
        c.lastName = "Lopez"
        c.countyID = county
        c.clinicianID = clinician
        c.dateOfBirth = LocalDate(year: 1990, month: 4, day: 2)
        return try store.save(c)
    }

    private func addSession(client: Int64, cents: Int, day: Int = 1) throws -> Int64 {
        var s = try store.newSession(clientID: client)
        s.amountCents = cents
        s.date = LocalDate(year: 2026, month: 3, day: day)
        return try store.save(s)
    }

    func testMigrationIsIdempotent() throws {
        XCTAssertEqual(store.db.userVersion, Schema.migrations.count)
        try Schema.migrate(store.db)
        XCTAssertEqual(store.db.userVersion, Schema.migrations.count)
    }

    func testCRUDRoundTrip() throws {
        var county = County()
        county.name = "Dane"
        county.contactName = "Pat"
        let countyID = try store.save(county)
        county.id = countyID
        county.city = "Madison"
        try store.save(county)
        XCTAssertEqual(try store.county(countyID)?.city, "Madison")

        let clientID = try makeClient(county: countyID)
        let client = try XCTUnwrap(store.client(clientID))
        XCTAssertEqual(client.countyName, "Dane")
        XCTAssertEqual(client.dateOfBirth, LocalDate(year: 1990, month: 4, day: 2))

        // Deleting a county unlinks its clients instead of deleting them.
        try store.deleteCounty(countyID)
        XCTAssertNil(try store.client(clientID)?.countyID)
    }

    func testNewSessionUsesSettingsDefaults() throws {
        var st = try store.settings()
        XCTAssertEqual(st.defaultCPTCode, "90834")
        st.defaultSessionRateCents = 12_500
        st.defaultSessionMinutes = 53
        st.defaultCPTCode = "90837"
        try store.save(st)

        let s = try store.newSession(clientID: 7)
        XCTAssertEqual(s.amountCents, 12_500)
        XCTAssertEqual(s.durationMinutes, 53)
        XCTAssertEqual(s.cptCode, "90837")
    }

    func testInvoiceRollsUpAndLocksSessions() throws {
        let clientID = try makeClient()
        let a = try addSession(client: clientID, cents: 10_000, day: 2)
        _ = try addSession(client: clientID, cents: 5_050, day: 1)

        let invoiceID = try store.createInvoice(clientID: clientID)
        let detail = try store.invoiceDetail(invoiceID)
        XCTAssertEqual(detail.invoice.totalCents, 15_050)
        XCTAssertEqual(detail.totalCents, 15_050)
        XCTAssertEqual(detail.sessions.map(\.date.day), [1, 2])
        XCTAssertEqual(detail.invoice.number, "1000")
        XCTAssertEqual(detail.fileName, "AL 03.01.2026 to 03.02.2026.pdf")
        XCTAssertEqual(detail.invoice.date, LocalDate(clock))
        let newDate = LocalDate(year: 2026, month: 4, day: 1)
        try store.setDate(newDate, invoiceID: invoiceID)
        XCTAssertEqual(try store.invoice(invoiceID)?.date, newDate)

        // Locked: no edits, no deletes, nothing left to invoice.
        var session = try XCTUnwrap(store.session(a))
        XCTAssertTrue(session.isLocked)
        session.amountCents = 1
        XCTAssertThrowsError(try store.save(session)) { XCTAssertEqual($0 as? StoreError, .sessionLocked) }
        XCTAssertThrowsError(try store.deleteSession(a)) { XCTAssertEqual($0 as? StoreError, .sessionLocked) }
        XCTAssertThrowsError(try store.createInvoice(clientID: clientID)) {
            XCTAssertEqual($0 as? StoreError, .noUninvoicedSessions)
        }

        // Deleting the invoice releases its sessions, but keeps the row, stamped.
        clock += 60
        try store.deleteInvoice(invoiceID)
        XCTAssertFalse(try XCTUnwrap(store.session(a)).isLocked)
        XCTAssertEqual(try store.uninvoicedSessions(clientID: clientID).count, 2)
        XCTAssertNil(try store.invoice(invoiceID))
        XCTAssertTrue(try store.invoices().isEmpty)
        let deletedAt = try store.db.queryOne("SELECT deleted_at FROM invoices WHERE id = ?", [.int(invoiceID)]) {
            $0.optionalInt(0)
        }
        XCTAssertEqual(deletedAt, Int64(clock.timeIntervalSince1970))
    }

    func testInvoiceNumbersCountUpFrom1000AndAreNeverReused() throws {
        let clientID = try makeClient()
        _ = try addSession(client: clientID, cents: 100)
        let first = try store.createInvoice(clientID: clientID)
        _ = try addSession(client: clientID, cents: 200)
        let second = try store.createInvoice(clientID: clientID)
        XCTAssertEqual(try store.invoice(first)?.number, "1000")
        XCTAssertEqual(try store.invoice(second)?.number, "1001")

        try store.deleteInvoice(second)
        let third = try store.createInvoice(clientID: clientID)
        XCTAssertEqual(try store.invoice(third)?.number, "1002")
    }

    func testDeletingClientIsSoft() throws {
        let clientID = try makeClient()
        _ = try addSession(client: clientID, cents: 100)
        _ = try store.createInvoice(clientID: clientID)
        _ = try addSession(client: clientID, cents: 100)
        try store.deleteClient(clientID)

        XCTAssertNil(try store.client(clientID))
        XCTAssertTrue(try store.clients().isEmpty)
        XCTAssertTrue(try store.sessions().isEmpty)
        XCTAssertTrue(try store.invoices().isEmpty)
        XCTAssertEqual(try store.summary(), Store.Summary())
        // Still in the file, stamped.
        let rows = try store.db.queryOne("""
            SELECT deleted_at, (SELECT COUNT(*) FROM sessions), (SELECT COUNT(*) FROM invoices)
            FROM clients WHERE id = ?
            """, [.int(clientID)]) { [$0.int(0), $0.int(1), $0.int(2)] }
        XCTAssertEqual(rows, [Int64(clock.timeIntervalSince1970), 2, 1])
    }

    func testArchivedClientStaysListed() throws {
        let clientID = try makeClient()
        try store.setArchived(true, clientID: clientID)
        XCTAssertEqual(try store.clients().map(\.isArchived), [true])
        try store.setArchived(false, clientID: clientID)
        XCTAssertEqual(try store.clients().map(\.isArchived), [false])
    }

    func testWontBillSessionsStayOffInvoices() throws {
        let clientID = try makeClient()
        let skipped = try addSession(client: clientID, cents: 7_000, day: 1)
        _ = try addSession(client: clientID, cents: 1_000, day: 2)
        try store.setWontBill(true, sessionID: skipped)

        XCTAssertTrue(try XCTUnwrap(store.session(skipped)).wontBill)
        XCTAssertEqual(try store.summary().uninvoicedCents, 1_000)
        let invoiceID = try store.createInvoice(clientID: clientID)
        XCTAssertEqual(try store.invoiceDetail(invoiceID).totalCents, 1_000)
        XCTAssertNil(try store.session(skipped)?.invoiceID)
        XCTAssertThrowsError(try store.createInvoice(clientID: clientID)) {
            XCTAssertEqual($0 as? StoreError, .noUninvoicedSessions)
        }

        try store.setWontBill(false, sessionID: skipped)
        XCTAssertEqual(try store.uninvoicedSessions(clientID: clientID).map(\.id), [skipped])
    }

    func testCountyOverridesSessionDefaults() throws {
        var st = try store.settings()
        st.defaultSessionRateCents = 10_000
        st.defaultSessionMinutes = 50
        try store.save(st)

        var county = County()
        county.name = "Dane"
        county.rateCents = 12_000
        county.cptCode = "90837"
        let countyID = try store.save(county)
        let clientID = try makeClient(county: countyID)

        let s = try store.newSession(clientID: clientID)
        XCTAssertEqual(s.amountCents, 12_000)
        XCTAssertEqual(s.durationMinutes, 50, "unset override falls back to Settings")
        XCTAssertEqual(s.cptCode, "90837")
        XCTAssertEqual(try store.county(countyID)?.sessionMinutes, nil)

        let plain = try store.newSession(clientID: try makeClient())
        XCTAssertEqual(plain.amountCents, 10_000)
        XCTAssertEqual(plain.cptCode, "90834")
    }

    func testSummary() throws {
        let clientID = try makeClient()
        _ = try addSession(client: clientID, cents: 1_000)
        let paid = try store.createInvoice(clientID: clientID)
        try store.setStatus(.paid, invoiceID: paid)
        clock += 1
        _ = try addSession(client: clientID, cents: 2_000)
        _ = try store.createInvoice(clientID: clientID)
        _ = try addSession(client: clientID, cents: 300)

        let s = try store.summary()
        XCTAssertEqual(s, Store.Summary(uninvoicedSessions: 1, uninvoicedCents: 300,
                                        outstandingInvoices: 1, outstandingCents: 2_000, paidCents: 1_000))
    }

    func testBackupCopiesEverything() throws {
        _ = try makeClient()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vicomp-backup-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        try store.db.backup(to: url.path)
        let copy = try Store(path: url.path)
        XCTAssertEqual(try copy.clients().map(\.fullName), ["Ana Lopez"])
    }

    func testTextIsBoundNotInterpolated() throws {
        var c = County()
        c.name = "O'Brien'); DROP TABLE counties; --"
        try store.save(c)
        XCTAssertEqual(try store.counties().map(\.name), [c.name])
    }
}

final class FromPartyTests: XCTestCase {
    func testClinicianFieldsOverrideSettings() {
        var st = Settings()
        st.practiceName = "Rivera Counseling"
        st.address = "1 Main St"
        st.phone = "555-0100"
        st.npi = "111"
        var c = Clinician()
        c.firstName = "Jo"
        c.lastName = "Rivera"
        c.credentials = "LCSW"
        c.phone = "555-0199"
        c.npi = "  "

        let from = FromParty(clinician: c, settings: st)
        XCTAssertEqual(from.practiceName, "Rivera Counseling")
        XCTAssertEqual(from.clinicianName, "Jo Rivera, LCSW")
        XCTAssertEqual(from.address, "1 Main St")
        XCTAssertEqual(from.phone, "555-0199")
        XCTAssertEqual(from.npi, "111", "blank clinician value falls back")

        XCTAssertEqual(FromParty(clinician: nil, settings: st).clinicianName, "")
    }
}

final class ValueTests: XCTestCase {
    func testMoney() {
        XCTAssertEqual(Money.format(123_450), "$1,234.50")
        XCTAssertEqual(Money.format(0), "$0.00")
        XCTAssertEqual(Money.cents(Decimal(string: "12.345")!), 1235)
        XCTAssertEqual(Money.cents(Decimal(string: "99.99")!), 9999)
        XCTAssertEqual(Money.decimal(1999), Decimal(string: "19.99"))
    }

    func testLocalDate() {
        XCTAssertEqual(LocalDate(string: "2026-03-09")?.description, "2026-03-09")
        XCTAssertEqual(LocalDate(year: 2026, month: 3, day: 9).dotted, "03.09.2026")
        XCTAssertEqual(LocalDate(year: 2026, month: 3, day: 9).us, "03/09/2026")
        XCTAssertNil(LocalDate(string: "2026-13-01"))
        XCTAssertNil(LocalDate(string: "nope"))
        XCTAssertLessThan(LocalDate(year: 2025, month: 12, day: 31), LocalDate(year: 2026, month: 1, day: 1))

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        let d = LocalDate(year: 2026, month: 3, day: 9)
        XCTAssertEqual(LocalDate(d.date(calendar: cal), calendar: cal), d)
    }

    func testCityLine() {
        XCTAssertEqual(cityLine(city: "Madison", state: "WI", zip: "53703"), "Madison, WI 53703")
        XCTAssertEqual(cityLine(city: "", state: "WI", zip: ""), "WI")
        XCTAssertEqual(cityLine(city: "Madison", state: "", zip: ""), "Madison")
    }

    func testPagination() {
        XCTAssertEqual(Pagination.pages(count: 0, firstPage: 10, otherPages: 20, footerRows: 3), [0..<0])
        XCTAssertEqual(Pagination.pages(count: 7, firstPage: 10, otherPages: 20, footerRows: 3), [0..<7])
        // 9 rows fit page one, but the footer then doesn't.
        XCTAssertEqual(Pagination.pages(count: 9, firstPage: 10, otherPages: 20, footerRows: 3), [0..<9, 9..<9])
        XCTAssertEqual(Pagination.pages(count: 25, firstPage: 10, otherPages: 20, footerRows: 3), [0..<10, 10..<25])
        XCTAssertEqual(Pagination.pages(count: 30, firstPage: 10, otherPages: 20, footerRows: 3),
                       [0..<10, 10..<30, 30..<30])
    }
}

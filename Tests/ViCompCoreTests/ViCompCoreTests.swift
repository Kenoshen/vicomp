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
        XCTAssertEqual(detail.invoice.number, "INV-\(Self.stamp(clock))-\(clientID)")

        // Locked: no edits, no deletes, nothing left to invoice.
        var session = try XCTUnwrap(store.session(a))
        XCTAssertTrue(session.isLocked)
        session.amountCents = 1
        XCTAssertThrowsError(try store.save(session)) { XCTAssertEqual($0 as? StoreError, .sessionLocked) }
        XCTAssertThrowsError(try store.deleteSession(a)) { XCTAssertEqual($0 as? StoreError, .sessionLocked) }
        XCTAssertThrowsError(try store.createInvoice(clientID: clientID)) {
            XCTAssertEqual($0 as? StoreError, .noUninvoicedSessions)
        }

        // Deleting the invoice releases its sessions.
        try store.deleteInvoice(invoiceID)
        XCTAssertFalse(try XCTUnwrap(store.session(a)).isLocked)
        XCTAssertEqual(try store.uninvoicedSessions(clientID: clientID).count, 2)
    }

    func testInvoiceNumbersStayUniqueWithinOneSecond() throws {
        let clientID = try makeClient()
        _ = try addSession(client: clientID, cents: 100)
        let first = try store.createInvoice(clientID: clientID)
        _ = try addSession(client: clientID, cents: 200)
        let second = try store.createInvoice(clientID: clientID)
        XCTAssertNotEqual(try store.invoice(first)?.number, try store.invoice(second)?.number)
    }

    func testDeletingClientCascades() throws {
        let clientID = try makeClient()
        _ = try addSession(client: clientID, cents: 100)
        _ = try store.createInvoice(clientID: clientID)
        _ = try addSession(client: clientID, cents: 100)
        try store.deleteClient(clientID)
        XCTAssertTrue(try store.sessions().isEmpty)
        XCTAssertTrue(try store.invoices().isEmpty)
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

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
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

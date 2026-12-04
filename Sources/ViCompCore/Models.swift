import Foundation

/// A calendar date with no time or time zone (a session date, a birth date).
/// Stored as "YYYY-MM-DD".
public struct LocalDate: Hashable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The calendar date of `date` in `calendar`'s time zone.
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    /// Parses "YYYY-MM-DD"; nil for anything else.
    public init?(string: String) {
        let parts = string.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public static var today: LocalDate { LocalDate(Date()) }

    /// Midnight at the start of this date in `calendar`'s time zone.
    public func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// "MM.DD.YYYY", as used in invoice file names.
    public var dotted: String { String(format: "%02d.%02d.%04d", month, day, year) }

    /// "MM/DD/YYYY", as printed on invoices.
    public var us: String { String(format: "%02d/%02d/%04d", month, day, year) }

    public static func < (a: LocalDate, b: LocalDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

/// Amounts are whole cents everywhere, so totals never pick up rounding error.
public enum Money {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        return f
    }()

    /// "$1,234.50"
    public static func format(_ cents: Int) -> String {
        formatter.string(from: NSDecimalNumber(decimal: decimal(cents)))!
    }

    public static func decimal(_ cents: Int) -> Decimal {
        Decimal(cents) / 100
    }

    /// Converts a dollar amount to cents, rounding half away from zero.
    public static func cents(_ dollars: Decimal) -> Int {
        var value = dollars * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}

public struct County: Identifiable, Hashable {
    public var id: Int64 = 0
    public var name = ""
    public var contactName = ""
    public var address = ""
    public var city = ""
    public var state = ""
    public var zip = ""
    public var phone = ""
    public var email = ""
    /// Session defaults for this county's clients; nil or empty uses Settings.
    public var rateCents: Int?
    public var sessionMinutes: Int?
    public var cptCode = ""
    public var createdAt = Date()

    public init() {}
}

public struct Clinician: Identifiable, Hashable {
    public var id: Int64 = 0
    public var firstName = ""
    public var lastName = ""
    public var credentials = ""
    public var npi = ""
    public var taxID = ""
    public var address = ""
    public var city = ""
    public var state = ""
    public var zip = ""
    public var phone = ""
    public var email = ""
    public var createdAt = Date()

    public init() {}

    public var name: String { "\(firstName) \(lastName)" }

    /// "Jane Doe, LCSW"
    public var fullName: String {
        credentials.isEmpty ? name : "\(name), \(credentials)"
    }
}

public struct Client: Identifiable, Hashable {
    public var id: Int64 = 0
    public var firstName = ""
    public var lastName = ""
    public var dateOfBirth: LocalDate?
    public var countyID: Int64?
    public var clinicianID: Int64?
    public var claimNumber = ""
    public var notes = ""
    public var createdAt = Date()
    /// Archived clients stay in the client list but leave every picker.
    public var archivedAt: Date?

    // Joined for display; ignored on save.
    public var countyName = ""
    public var clinicianName = ""

    public init() {}

    public var fullName: String { "\(firstName) \(lastName)" }
    public var isArchived: Bool { archivedAt != nil }

    /// "AL" for Ana Lopez.
    public var initials: String {
        [firstName, lastName].compactMap { $0.trimmingCharacters(in: .whitespaces).first }
            .map { String($0).uppercased() }.joined()
    }
}

public struct Session: Identifiable, Hashable {
    public var id: Int64 = 0
    public var clientID: Int64 = 0
    public var date = LocalDate.today
    public var durationMinutes = 0
    public var amountCents = 0
    public var cptCode = Settings.fallbackCPTCode
    public var notes = ""
    public var invoiceID: Int64?
    public var createdAt = Date()
    /// When the user chose never to bill this session; it then stays off invoices.
    public var wontBillAt: Date?

    // Joined for display; ignored on save.
    public var clientName = ""
    public var invoiceNumber = ""

    public init() {}

    /// Invoiced sessions can't be edited or deleted, so invoice totals stay true.
    public var isLocked: Bool { invoiceID != nil }
    public var wontBill: Bool { wontBillAt != nil }
}

public enum InvoiceStatus: String, CaseIterable, Identifiable {
    case draft, sent, paid
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

public struct Invoice: Identifiable, Hashable {
    public var id: Int64 = 0
    public var clientID: Int64 = 0
    public var number = ""
    public var status = InvoiceStatus.draft
    public var totalCents = 0
    public var createdAt = Date()
    /// The date printed on the invoice: the day it was created unless changed.
    public var date = LocalDate.today

    public var clientName = ""

    public init() {}
}

/// App-wide settings (a single row).
public struct Settings: Hashable {
    public static let fallbackCPTCode = "90834"

    public var makeChecksPayableTo = ""
    public var defaultSessionRateCents = 0
    public var defaultSessionMinutes = 50
    public var defaultCPTCode = fallbackCPTCode

    // Practice / billing identity: the invoice "From" block. A clinician's own
    // non-empty value for the same field overrides these on their invoices.
    public var practiceName = ""
    public var address = ""
    public var city = ""
    public var state = ""
    public var zip = ""
    public var phone = ""
    public var email = ""
    public var taxID = ""
    public var npi = ""

    public init() {}
}

/// The invoice "From" block: practice details from Settings, with any non-empty
/// clinician field taking precedence.
public struct FromParty: Equatable {
    public var clinicianName = ""
    public var practiceName = ""
    public var address = ""
    public var city = ""
    public var state = ""
    public var zip = ""
    public var phone = ""
    public var email = ""
    public var taxID = ""
    public var npi = ""

    public init(clinician: Clinician?, settings: Settings) {
        func pick(_ override: String?, _ fallback: String) -> String {
            if let override, !override.trimmingCharacters(in: .whitespaces).isEmpty { return override }
            return fallback
        }
        practiceName = settings.practiceName
        address = pick(clinician?.address, settings.address)
        city = pick(clinician?.city, settings.city)
        state = pick(clinician?.state, settings.state)
        zip = pick(clinician?.zip, settings.zip)
        phone = pick(clinician?.phone, settings.phone)
        email = pick(clinician?.email, settings.email)
        taxID = pick(clinician?.taxID, settings.taxID)
        npi = pick(clinician?.npi, settings.npi)
        clinicianName = clinician?.fullName ?? ""
    }
}

/// Everything shown on an invoice page or PDF.
public struct InvoiceDetail {
    public var invoice: Invoice
    public var client: Client
    public var county: County?
    public var clinician: Clinician?
    public var sessions: [Session]
    public var settings: Settings
    public var from: FromParty

    public var totalCents: Int { sessions.reduce(0) { $0 + $1.amountCents } }

    /// "AL 03.01.2026 to 03.29.2026.pdf": client initials and the session date range.
    public var fileName: String {
        guard let first = sessions.map(\.date).min(), let last = sessions.map(\.date).max() else {
            return "\(client.initials) \(invoice.number).pdf"
        }
        return "\(client.initials) \(first.dotted) to \(last.dotted).pdf"
    }
}

/// "City, ST 12345", dropping whatever parts are blank.
public func cityLine(city: String, state: String, zip: String) -> String {
    let stateZip = [state, zip].filter { !$0.isEmpty }.joined(separator: " ")
    return [city, stateZip].filter { !$0.isEmpty }.joined(separator: ", ")
}

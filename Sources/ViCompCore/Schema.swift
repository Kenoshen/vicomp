/// Schema migrations, applied in order. `PRAGMA user_version` records how many
/// have run. Never edit a shipped migration: append a new one.
enum Schema {
    static let migrations: [String] = [
        // 1: initial schema. Money is stored as integer cents; dates as
        // "YYYY-MM-DD" text; timestamps as Unix seconds.
        """
        CREATE TABLE counties (
            id           INTEGER PRIMARY KEY,
            name         TEXT NOT NULL,
            contact_name TEXT NOT NULL DEFAULT '',
            address      TEXT NOT NULL DEFAULT '',
            city         TEXT NOT NULL DEFAULT '',
            state        TEXT NOT NULL DEFAULT '',
            zip          TEXT NOT NULL DEFAULT '',
            phone        TEXT NOT NULL DEFAULT '',
            email        TEXT NOT NULL DEFAULT '',
            created_at   INTEGER NOT NULL
        );

        CREATE TABLE clinicians (
            id          INTEGER PRIMARY KEY,
            first_name  TEXT NOT NULL,
            last_name   TEXT NOT NULL,
            credentials TEXT NOT NULL DEFAULT '',
            npi         TEXT NOT NULL DEFAULT '',
            tax_id      TEXT NOT NULL DEFAULT '',
            address     TEXT NOT NULL DEFAULT '',
            city        TEXT NOT NULL DEFAULT '',
            state       TEXT NOT NULL DEFAULT '',
            zip         TEXT NOT NULL DEFAULT '',
            phone       TEXT NOT NULL DEFAULT '',
            email       TEXT NOT NULL DEFAULT '',
            created_at  INTEGER NOT NULL
        );

        CREATE TABLE clients (
            id            INTEGER PRIMARY KEY,
            first_name    TEXT NOT NULL,
            last_name     TEXT NOT NULL,
            date_of_birth TEXT,
            county_id     INTEGER REFERENCES counties(id) ON DELETE SET NULL,
            clinician_id  INTEGER REFERENCES clinicians(id) ON DELETE SET NULL,
            claim_number  TEXT NOT NULL DEFAULT '',
            notes         TEXT NOT NULL DEFAULT '',
            created_at    INTEGER NOT NULL
        );

        CREATE TABLE invoices (
            id             INTEGER PRIMARY KEY,
            client_id      INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
            invoice_number TEXT NOT NULL UNIQUE,
            status         TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'paid')),
            total_cents    INTEGER NOT NULL DEFAULT 0,
            created_at     INTEGER NOT NULL
        );

        CREATE TABLE sessions (
            id               INTEGER PRIMARY KEY,
            client_id        INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
            session_date     TEXT NOT NULL,
            duration_minutes INTEGER NOT NULL DEFAULT 0,
            amount_cents     INTEGER NOT NULL DEFAULT 0,
            cpt_code         TEXT NOT NULL DEFAULT '90834',
            notes            TEXT NOT NULL DEFAULT '',
            invoice_id       INTEGER REFERENCES invoices(id) ON DELETE SET NULL,
            created_at       INTEGER NOT NULL
        );

        CREATE INDEX idx_clients_county_id ON clients(county_id);
        CREATE INDEX idx_clients_clinician_id ON clients(clinician_id);
        CREATE INDEX idx_sessions_client_id ON sessions(client_id);
        CREATE INDEX idx_sessions_invoice_id ON sessions(invoice_id);
        CREATE INDEX idx_invoices_client_id ON invoices(client_id);

        -- Singleton settings row: id is pinned to 1.
        CREATE TABLE settings (
            id                          INTEGER PRIMARY KEY CHECK (id = 1),
            make_checks_payable_to      TEXT NOT NULL DEFAULT '',
            default_session_rate_cents  INTEGER NOT NULL DEFAULT 0,
            default_session_minutes     INTEGER NOT NULL DEFAULT 50,
            default_cpt_code            TEXT NOT NULL DEFAULT '90834',
            practice_name               TEXT NOT NULL DEFAULT '',
            address                     TEXT NOT NULL DEFAULT '',
            city                        TEXT NOT NULL DEFAULT '',
            state                       TEXT NOT NULL DEFAULT '',
            zip                         TEXT NOT NULL DEFAULT '',
            phone                       TEXT NOT NULL DEFAULT '',
            email                       TEXT NOT NULL DEFAULT '',
            tax_id                      TEXT NOT NULL DEFAULT '',
            npi                         TEXT NOT NULL DEFAULT ''
        );
        INSERT INTO settings (id) VALUES (1);
        """,
    ]

    static func migrate(_ db: Database) throws {
        let current = db.userVersion
        guard current < migrations.count else { return }
        for version in current..<migrations.count {
            try db.transaction {
                try db.execute(migrations[version])
                try db.setUserVersion(version + 1)
            }
        }
    }
}

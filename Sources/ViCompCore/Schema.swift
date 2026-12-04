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

        // 2: soft deletes and archiving (Unix-second timestamps, NULL = not
        // set), sessions marked as never to be billed, per-county session
        // defaults (NULL / '' = use Settings), and sequential invoice numbers.
        """
        ALTER TABLE clients ADD COLUMN archived_at INTEGER;
        ALTER TABLE clients ADD COLUMN deleted_at INTEGER;
        ALTER TABLE invoices ADD COLUMN deleted_at INTEGER;
        ALTER TABLE sessions ADD COLUMN wont_bill_at INTEGER;
        ALTER TABLE counties ADD COLUMN rate_cents INTEGER;
        ALTER TABLE counties ADD COLUMN session_minutes INTEGER;
        ALTER TABLE counties ADD COLUMN cpt_code TEXT NOT NULL DEFAULT '';
        ALTER TABLE settings ADD COLUMN next_invoice_number INTEGER NOT NULL DEFAULT 1000;
        """,

        // 3: the date printed on an invoice ("YYYY-MM-DD"), editable. Existing
        // invoices take the local date they were created.
        """
        ALTER TABLE invoices ADD COLUMN invoice_date TEXT;
        UPDATE invoices SET invoice_date = date(created_at, 'unixepoch', 'localtime');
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

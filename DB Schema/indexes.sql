USE ledger;

-- Account-scoped history access; account_id prefixes also support its FK.
CREATE INDEX IF NOT EXISTS transfers_sender_created_idx
    ON transfers (from_account_id, created_at DESC, id)
    STORING (currency_code, amount_minor);
CREATE INDEX IF NOT EXISTS transfers_recipient_created_idx
    ON transfers (to_account_id, created_at DESC, id)
    STORING (currency_code, amount_minor);

-- The ledger_entries view reads these sender/recipient indexes. The unique
-- idempotency constraint is indexed by CockroachDB. Stored columns keep
-- account-history view reads covering without a primary-index join.

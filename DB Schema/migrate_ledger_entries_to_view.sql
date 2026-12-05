-- Run once against databases created with the earlier physical ledger_entries
-- table. This preserves existing postings under an archival name; it does not
-- delete or reconcile them. Apply schema.sql after this rename to create the
-- read-only view with the original name.
USE ledger;
ALTER TABLE ledger_entries RENAME TO ledger_entries_legacy;

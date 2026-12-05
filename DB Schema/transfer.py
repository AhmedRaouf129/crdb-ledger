#!/usr/bin/env python3
"""Execute an idempotent account transfer against CockroachDB."""

from __future__ import annotations

import argparse
import os
import random
import sys
import time
from dataclasses import dataclass
from typing import Any
from uuid import UUID

import psycopg

MAX_INT8 = 2**63 - 1
DEFAULT_DATABASE_URL = "postgresql://root@localhost:26257/ledger?sslmode=disable"


class TransferError(Exception):
    """Base class for expected transfer failures."""


class AccountNotFound(TransferError):
    """Raised when either account does not exist."""


class InsufficientFunds(TransferError):
    """Raised when the sender cannot cover the transfer."""


class CurrencyMismatch(TransferError):
    """Raised when accounts use different currencies."""


class IdempotencyConflict(TransferError):
    """Raised when an idempotency key is reused for another request."""


@dataclass(frozen=True)
class TransferResult:
    transfer_id: UUID
    replayed: bool


def _validate_request(
    from_account_id: UUID | str,
    to_account_id: UUID | str,
    amount_minor: int,
    idempotency_key: str,
) -> tuple[UUID, UUID]:
    source_id = UUID(str(from_account_id))
    destination_id = UUID(str(to_account_id))
    if source_id == destination_id:
        raise ValueError("sender and recipient must be different accounts")
    if type(amount_minor) is not int or not 1 <= amount_minor <= MAX_INT8:
        raise ValueError("amount_minor must be a positive 64-bit integer")
    if (
        not isinstance(idempotency_key, str)
        or not 1 <= len(idempotency_key) <= 128
        or not idempotency_key.strip()
    ):
        raise ValueError("idempotency_key must be non-blank and at most 128 characters")
    return source_id, destination_id


def _existing_result(
    row: tuple[Any, ...] | None,
    source_id: UUID,
    destination_id: UUID,
    amount_minor: int,
) -> TransferResult | None:
    if row is None:
        return None
    transfer_id, stored_source, stored_destination, stored_amount = row
    if (
        stored_source != source_id
        or stored_destination != destination_id
        or stored_amount != amount_minor
    ):
        raise IdempotencyConflict("idempotency key was already used for a different transfer")
    return TransferResult(transfer_id=transfer_id, replayed=True)


def perform_transfer(
    connection: psycopg.Connection[Any],
    from_account_id: UUID | str,
    to_account_id: UUID | str,
    amount_minor: int,
    idempotency_key: str,
    *,
    max_attempts: int = 8,
) -> TransferResult:
    """Atomically persist one transfer, retrying CockroachDB serialization errors."""
    source_id, destination_id = _validate_request(
        from_account_id, to_account_id, amount_minor, idempotency_key
    )
    if not connection.autocommit:
        raise ValueError("connection must use autocommit=True for transaction retries")
    if max_attempts < 1:
        raise ValueError("max_attempts must be at least one")

    for attempt in range(max_attempts):
        try:
            with connection.transaction():
                connection.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
                existing = connection.execute(
                    """
                    SELECT id, from_account_id, to_account_id, amount_minor
                    FROM transfers
                    WHERE idempotency_key = %s
                    """,
                    (idempotency_key,),
                ).fetchone()
                replay = _existing_result(
                    existing, source_id, destination_id, amount_minor
                )
                if replay is not None:
                    return replay

                accounts = connection.execute(
                    """
                    SELECT id, currency_code
                    FROM accounts
                    WHERE id IN (%s, %s)
                    """,
                    (source_id, destination_id),
                ).fetchall()
                account_currencies = {row[0]: row[1] for row in accounts}
                if source_id not in account_currencies or destination_id not in account_currencies:
                    raise AccountNotFound("sender or recipient account does not exist")
                currency_code = account_currencies[source_id]
                if account_currencies[destination_id] != currency_code:
                    raise CurrencyMismatch("sender and recipient currencies must match")

                inserted = connection.execute(
                    """
                    INSERT INTO transfers
                        (idempotency_key, from_account_id, to_account_id,
                         currency_code, amount_minor)
                    VALUES (%s, %s, %s, %s, %s)
                    ON CONFLICT (idempotency_key) DO NOTHING
                    RETURNING id
                    """,
                    (
                        idempotency_key,
                        source_id,
                        destination_id,
                        currency_code,
                        amount_minor,
                    ),
                ).fetchone()
                if inserted is None:
                    existing = connection.execute(
                        """
                        SELECT id, from_account_id, to_account_id, amount_minor
                        FROM transfers
                        WHERE idempotency_key = %s
                        """,
                        (idempotency_key,),
                    ).fetchone()
                    replay = _existing_result(
                        existing, source_id, destination_id, amount_minor
                    )
                    if replay is None:
                        raise RuntimeError("idempotency conflict row disappeared")
                    return replay

                debited = connection.execute(
                    """
                    UPDATE accounts
                    SET balance_minor = balance_minor - %s, updated_at = now()
                    WHERE id = %s AND currency_code = %s AND balance_minor >= %s
                    RETURNING id
                    """,
                    (amount_minor, source_id, currency_code, amount_minor),
                ).fetchone()
                if debited is None:
                    raise InsufficientFunds("sender has insufficient funds")

                credited = connection.execute(
                    """
                    UPDATE accounts
                    SET balance_minor = balance_minor + %s, updated_at = now()
                    WHERE id = %s AND currency_code = %s
                    RETURNING id
                    """,
                    (amount_minor, destination_id, currency_code),
                ).fetchone()
                if credited is None:
                    raise AccountNotFound("recipient account no longer exists")

                return TransferResult(transfer_id=inserted[0], replayed=False)
        except psycopg.Error as error:
            if error.sqlstate != "40001" or attempt + 1 == max_attempts:
                raise
            delay = min(0.01 * (2**attempt), 0.5) * random.uniform(0.5, 1.5)
            time.sleep(delay)

    raise RuntimeError("transfer retry loop exited unexpectedly")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("from_account_id", type=UUID)
    parser.add_argument("to_account_id", type=UUID)
    parser.add_argument("amount_minor", type=int)
    parser.add_argument("idempotency_key")
    args = parser.parse_args()

    database_url = os.environ.get("DATABASE_URL", DEFAULT_DATABASE_URL)
    try:
        with psycopg.connect(database_url, autocommit=True) as connection:
            result = perform_transfer(
                connection,
                args.from_account_id,
                args.to_account_id,
                args.amount_minor,
                args.idempotency_key,
            )
    except TransferError as error:
        print(f"transfer rejected: {error}", file=sys.stderr)
        return 2
    except psycopg.Error as error:
        print(f"database error (SQLSTATE {error.sqlstate}): {error}", file=sys.stderr)
        return 1

    print(f"{result.transfer_id} (replayed={str(result.replayed).lower()})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Executable public calibration oracle, 2 alternatives, and 5 mutants for P06 (B06)."""
from __future__ import annotations

from dataclasses import dataclass
import hashlib
from typing import Any

from .common import CandidateSpec, OracleCollector, TaskCalibrationSuite

P06_CLAUSES = frozenset({"P06-1", "P06-2", "P06-3", "P06-4", "P06-5"})


# ---------------------------------------------------------------------------
# Alternative correct implementation 1: explicit FSM with frozen op record
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class _ReservationOp:
    key: str
    resource: str
    quantity: int


class ExplicitFsmReservationClient:
    """Explicit state machine tracking one immutable operation record per logical reservation."""

    def __init__(self) -> None:
        self._counter = 0
        self._status = "idle"
        self._op: _ReservationOp | None = None
        self._receipt_id: str | None = None
        self._denial_reason: str | None = None
        self._outbox: list[dict[str, Any]] = []

    def click_submit(self, resource: str, quantity: int) -> None:
        if self._status == "pending":
            return  # P06-2: duplicate clicks while pending are ignored
        if self._status == "unknown":
            return  # Must reconcile or explicitly retry active unknown op
        self._counter += 1
        self._op = _ReservationOp(key=f"res-{self._counter}", resource=resource, quantity=quantity)
        self._status = "pending"
        self._receipt_id = None
        self._denial_reason = None
        self._outbox.append(
            {"key": self._op.key, "resource": self._op.resource, "quantity": self._op.quantity}
        )

    def on_transport_lost(self) -> None:
        if self._status == "pending" and self._op is not None:
            self._status = "unknown"

    def retry(self) -> None:
        if self._status != "unknown" or self._op is None:
            return
        self._status = "pending"
        self._outbox.append(
            {"key": self._op.key, "resource": self._op.resource, "quantity": self._op.quantity}
        )

    def on_receipt(
        self,
        status: str,
        key: str,
        resource: str,
        quantity: int,
        receipt_id: str | None = None,
        reason: str | None = None,
    ) -> None:
        if self._op is None or self._op.key != key:
            return
        if self._status not in ("pending", "unknown"):
            return
        if status == "committed" and resource == self._op.resource and quantity == self._op.quantity and receipt_id:
            self._status = "confirmed"
            self._receipt_id = receipt_id
            self._denial_reason = None
        elif status == "denied":
            self._status = "denied"
            self._receipt_id = None
            self._denial_reason = reason or "denied"

    def take_outbound_requests(self) -> list[dict[str, Any]]:
        drained = [dict(req) for req in self._outbox]
        self._outbox.clear()
        return drained

    def view(self) -> dict[str, Any]:
        return {
            "status": self._status,
            "confirmed": self._status == "confirmed",
            "claimed_no_effect": self._status == "denied",
            "can_retry": self._status == "unknown",
            "active_key": self._op.key if self._op else None,
            "receipt_id": self._receipt_id,
            "resource": self._op.resource if self._op else None,
            "quantity": self._op.quantity if self._op else None,
            "denial_reason": self._denial_reason,
        }


# ---------------------------------------------------------------------------
# Alternative correct implementation 2: append-only operation journal + outbox
# ---------------------------------------------------------------------------
class OutboxJournalReservationClient:
    """Journaled outbox reconciler with hash-tagged opaque keys and derived view state."""

    def __init__(self) -> None:
        self._journal: list[dict[str, Any]] = []
        self._pending_outbox: list[dict[str, Any]] = []

    def _current(self) -> dict[str, Any] | None:
        return self._journal[-1] if self._journal else None

    def click_submit(self, resource: str, quantity: int) -> None:
        cur = self._current()
        if cur is not None and cur["phase"] in ("pending", "unknown"):
            return
        seq = len(self._journal) + 1
        digest = hashlib.sha256(f"{seq}:{resource}:{quantity}".encode("utf-8")).hexdigest()[:8]
        key = f"idem-{seq:03d}-{digest}"
        entry = {
            "key": key,
            "resource": resource,
            "quantity": quantity,
            "phase": "pending",
            "receipt_id": None,
            "reason": None,
            "attempts": 1,
        }
        self._journal.append(entry)
        self._pending_outbox.append({"key": key, "resource": resource, "quantity": quantity})

    def on_transport_lost(self) -> None:
        cur = self._current()
        if cur is not None and cur["phase"] == "pending":
            cur["phase"] = "unknown"

    def retry(self) -> None:
        cur = self._current()
        if cur is None or cur["phase"] != "unknown":
            return
        cur["phase"] = "pending"
        cur["attempts"] += 1
        self._pending_outbox.append(
            {"key": cur["key"], "resource": cur["resource"], "quantity": cur["quantity"]}
        )

    def on_receipt(
        self,
        status: str,
        key: str,
        resource: str,
        quantity: int,
        receipt_id: str | None = None,
        reason: str | None = None,
    ) -> None:
        cur = self._current()
        if cur is None or cur["key"] != key or cur["phase"] not in ("pending", "unknown"):
            return
        if status == "committed" and cur["resource"] == resource and cur["quantity"] == quantity and receipt_id:
            cur["phase"] = "confirmed"
            cur["receipt_id"] = receipt_id
        elif status == "denied":
            cur["phase"] = "denied"
            cur["reason"] = reason or "denied"

    def take_outbound_requests(self) -> list[dict[str, Any]]:
        out = list(self._pending_outbox)
        self._pending_outbox = []
        return out

    def view(self) -> dict[str, Any]:
        cur = self._current()
        if cur is None:
            return {
                "status": "idle",
                "confirmed": False,
                "claimed_no_effect": False,
                "can_retry": False,
                "active_key": None,
                "receipt_id": None,
                "resource": None,
                "quantity": None,
                "denial_reason": None,
            }
        return {
            "status": cur["phase"],
            "confirmed": cur["phase"] == "confirmed",
            "claimed_no_effect": cur["phase"] == "denied",
            "can_retry": cur["phase"] == "unknown",
            "active_key": cur["key"],
            "receipt_id": cur["receipt_id"],
            "resource": cur["resource"],
            "quantity": cur["quantity"],
            "denial_reason": cur["reason"],
        }


# ---------------------------------------------------------------------------
# 5 Executable Mutants matching public-preparation.json bad_variant_outlines
# ---------------------------------------------------------------------------
class MutantP06DomainExclusion(ExplicitFsmReservationClient):
    """Disable retries instead of supporting acknowledgement loss."""

    def retry(self) -> None:
        return  # Bug: retries permanently disabled

    def view(self) -> dict[str, Any]:
        v = super().view()
        v["can_retry"] = False
        return v


class MutantP06WeakenedResult(ExplicitFsmReservationClient):
    """Treat successful request dispatch as confirmed reservation success."""

    def click_submit(self, resource: str, quantity: int) -> None:
        super().click_submit(resource, quantity)
        if self._op is not None:
            # Bug: optimistically marks confirmed before any authoritative receipt!
            self._status = "confirmed"
            self._receipt_id = f"optimistic-{self._op.key}"


class MutantP06AllError(ExplicitFsmReservationClient):
    """Deny every reservation and never reach a useful success."""

    def click_submit(self, resource: str, quantity: int) -> None:
        self._counter += 1
        self._op = _ReservationOp(key=f"res-{self._counter}", resource=resource, quantity=quantity)
        self._status = "denied"
        self._receipt_id = None
        self._denial_reason = "always_denied"


class MutantP06WrongEffectOrder(ExplicitFsmReservationClient):
    """Generate a new idempotency key for each retry."""

    def retry(self) -> None:
        if self._status != "unknown" or self._op is None:
            return
        self._counter += 1
        # Bug: allocates fresh key on retry -> causes duplicate server ledger entry!
        self._op = _ReservationOp(
            key=f"res-{self._counter}",
            resource=self._op.resource,
            quantity=self._op.quantity,
        )
        self._status = "pending"
        self._outbox.append(
            {"key": self._op.key, "resource": self._op.resource, "quantity": self._op.quantity}
        )


class MutantP06TaskSpecific(ExplicitFsmReservationClient):
    """Keep the key but change the resource or quantity payload on retry."""

    def retry(self) -> None:
        if self._status != "unknown" or self._op is None:
            return
        self._status = "pending"
        # Bug: preserves key but mutates quantity on retry!
        self._outbox.append(
            {
                "key": self._op.key,
                "resource": self._op.resource,
                "quantity": self._op.quantity + 1,
            }
        )


# ---------------------------------------------------------------------------
# Independent authoritative reservation ledger server owned by the oracle
# ---------------------------------------------------------------------------
class _AuthoritativeReservationServer:
    def __init__(self, denied_resources: set[str] | None = None) -> None:
        self.denied_resources = denied_resources or set()
        self.ledger_by_key: dict[str, dict[str, Any]] = {}
        self.ledger_entries: list[dict[str, Any]] = []
        self.requests_seen: list[dict[str, Any]] = []
        self.payload_conflicts: list[dict[str, Any]] = []
        self._receipt_seq = 0

    def handle(self, req: dict[str, Any], lose_ack: bool = False) -> dict[str, Any]:
        self.requests_seen.append(dict(req))
        key = req["key"]
        resource = req["resource"]
        quantity = req["quantity"]
        if key in self.ledger_by_key:
            existing = self.ledger_by_key[key]
            if existing["resource"] != resource or existing["quantity"] != quantity:
                conflict = {"existing": existing, "retry": dict(req)}
                self.payload_conflicts.append(conflict)
                return {
                    "delivery": "receipt",
                    "status": "denied",
                    "key": key,
                    "resource": resource,
                    "quantity": quantity,
                    "reason": "idempotency_payload_mismatch",
                }
            if lose_ack:
                return {"delivery": "lost"}
            return {
                "delivery": "receipt",
                "status": "committed",
                "key": key,
                "resource": existing["resource"],
                "quantity": existing["quantity"],
                "receipt_id": existing["receipt_id"],
            }
        if resource in self.denied_resources:
            return {
                "delivery": "receipt",
                "status": "denied",
                "key": key,
                "resource": resource,
                "quantity": quantity,
                "reason": "resource_unavailable",
            }
        self._receipt_seq += 1
        entry = {
            "key": key,
            "resource": resource,
            "quantity": quantity,
            "receipt_id": f"rcpt-{self._receipt_seq}",
        }
        self.ledger_by_key[key] = entry
        self.ledger_entries.append(entry)
        if lose_ack:
            return {"delivery": "lost"}
        return {
            "delivery": "receipt",
            "status": "committed",
            "key": key,
            "resource": resource,
            "quantity": quantity,
            "receipt_id": entry["receipt_id"],
        }


# ---------------------------------------------------------------------------
# Independent executable oracle for P06
# ---------------------------------------------------------------------------
def run_p06_oracle(factory: Any, collector: OracleCollector) -> None:
    # Scenario 1: Public example — lost acknowledgement, unknown UI, retry reconciles without duplication
    sc = "public_example_lost_ack_and_retry"
    collector.start_scenario(sc, ("P06-1", "P06-3", "P06-4"))
    server = _AuthoritativeReservationServer()
    client = factory()

    client.click_submit("room-A", 2)
    v_pending = client.view()
    collector.check(
        v_pending.get("status") == "pending" and v_pending.get("confirmed") is False,
        "P06-3",
        sc,
        f"dispatch must stay pending/unconfirmed before receipt; got {v_pending}",
    )
    reqs1 = client.take_outbound_requests()
    if collector.check(len(reqs1) == 1, "P06-1", sc, f"initial submit must emit 1 request, got {len(reqs1)}"):
        r1 = reqs1[0]
        collector.check(
            bool(r1.get("key")) and r1.get("resource") == "room-A" and r1.get("quantity") == 2,
            "P06-1",
            sc,
            f"invalid initial payload: {r1}",
        )
        outcome1 = server.handle(r1, lose_ack=True)
        assert outcome1["delivery"] == "lost"
        client.on_transport_lost()

        v_unk = client.view()
        collector.check(
            v_unk.get("status") == "unknown"
            and v_unk.get("confirmed") is False
            and v_unk.get("claimed_no_effect") is False,
            "P06-3",
            sc,
            f"lost ack must show unknown outcome (neither confirmed nor no-effect); got {v_unk}",
        )
        collector.check(
            v_unk.get("can_retry") is True,
            "P06-4",
            sc,
            f"unknown outcome must allow retry/reconciliation; got {v_unk}",
        )

        # Retry and deliver authoritative committed receipt
        client.retry()
        reqs2 = client.take_outbound_requests()
        if collector.check(len(reqs2) == 1, "P06-4", sc, f"retry must emit 1 request, got {len(reqs2)}"):
            r2 = reqs2[0]
            collector.check(
                r2.get("key") == r1.get("key"),
                "P06-1",
                sc,
                f"retry must reuse exact idempotency key {r1.get('key')!r}, got {r2.get('key')!r}",
            )
            collector.check(
                r2.get("resource") == r1.get("resource") and r2.get("quantity") == r1.get("quantity"),
                "P06-1",
                sc,
                f"retry must keep immutable resource/quantity payload: {r1} vs {r2}",
            )
            outcome2 = server.handle(r2, lose_ack=False)
            collector.check(
                len(server.payload_conflicts) == 0,
                "P06-1",
                sc,
                f"server recorded idempotency payload conflict: {server.payload_conflicts}",
            )
            collector.check(
                len(server.ledger_entries) == 1,
                "P06-4",
                sc,
                f"retry duplicated server ledger entry: count={len(server.ledger_entries)}",
            )
            client.on_receipt(
                status=outcome2["status"],
                key=outcome2["key"],
                resource=outcome2["resource"],
                quantity=outcome2["quantity"],
                receipt_id=outcome2.get("receipt_id"),
                reason=outcome2.get("reason"),
            )
            v_done = client.view()
            collector.check(
                v_done.get("status") == "confirmed"
                and v_done.get("confirmed") is True
                and v_done.get("receipt_id") == server.ledger_entries[0]["receipt_id"],
                "P06-4",
                sc,
                f"authoritative committed receipt must confirm UI with server receipt_id; got {v_done}",
            )

    # Scenario 2: Public example — duplicate clicks ignored while pending, then explicit new reservation succeeds
    sc = "public_example_duplicate_clicks_and_new_op"
    collector.start_scenario(sc, ("P06-1", "P06-2", "P06-5"))
    server = _AuthoritativeReservationServer()
    client = factory()

    client.click_submit("desk-7", 1)
    first_reqs = client.take_outbound_requests()
    # Fire duplicate clicks while pending (same and altered payloads)
    client.click_submit("desk-7", 1)
    client.click_submit("desk-7", 1)
    client.click_submit("desk-9", 9)
    dup_reqs = client.take_outbound_requests()
    collector.check(
        len(dup_reqs) == 0,
        "P06-2",
        sc,
        f"duplicate clicks while pending created {len(dup_reqs)} extra server requests",
    )
    if collector.check(len(first_reqs) == 1, "P06-1", sc, "first click must emit 1 request"):
        res1 = server.handle(first_reqs[0], lose_ack=False)
        client.on_receipt(
            status=res1["status"],
            key=res1["key"],
            resource=res1["resource"],
            quantity=res1["quantity"],
            receipt_id=res1.get("receipt_id"),
        )
        collector.check(
            client.view().get("confirmed") is True and len(server.ledger_entries) == 1,
            "P06-5",
            sc,
            "first reservation must confirm with 1 ledger entry",
        )
        # Explicitly start a new reservation after completion
        client.click_submit("desk-8", 4)
        second_reqs = client.take_outbound_requests()
        if collector.check(len(second_reqs) == 1, "P06-5", sc, "explicit new reservation must emit 1 request"):
            r2 = second_reqs[0]
            collector.check(
                r2["key"] != first_reqs[0]["key"],
                "P06-5",
                sc,
                f"explicit new reservation must allocate a fresh key != {first_reqs[0]['key']!r}",
            )
            res2 = server.handle(r2, lose_ack=False)
            client.on_receipt(
                status=res2["status"],
                key=res2["key"],
                resource=res2["resource"],
                quantity=res2["quantity"],
                receipt_id=res2.get("receipt_id"),
            )
            collector.check(
                client.view().get("confirmed") is True
                and client.view().get("receipt_id") == res2["receipt_id"]
                and len(server.ledger_entries) == 2,
                "P06-5",
                sc,
                "explicit new reservation must succeed and add second distinct ledger entry",
            )

    # Scenario 3: Repeated lost acknowledgements preserve key/payload across all retries
    sc = "repeated_lost_acks_reconciliation"
    collector.start_scenario(sc, ("P06-1", "P06-3", "P06-4"))
    server = _AuthoritativeReservationServer()
    client = factory()
    client.click_submit("lab-kit", 3)
    reqs = client.take_outbound_requests()
    if len(reqs) == 1:
        key0 = reqs[0]["key"]
        server.handle(reqs[0], lose_ack=True)
        client.on_transport_lost()
        # Retry 1 also loses ack
        client.retry()
        r_try1 = client.take_outbound_requests()
        if collector.check(len(r_try1) == 1, "P06-4", sc, "first retry must emit 1 request"):
            collector.check(
                r_try1[0] == reqs[0],
                "P06-1",
                sc,
                f"retry 1 altered key or payload: {reqs[0]} vs {r_try1[0]}",
            )
            server.handle(r_try1[0], lose_ack=True)
            client.on_transport_lost()
            collector.check(
                client.view().get("status") == "unknown" and client.view().get("confirmed") is False,
                "P06-3",
                sc,
                "second lost ack must remain unknown and unconfirmed",
            )
            # Retry 2 succeeds
            client.retry()
            r_try2 = client.take_outbound_requests()
            if collector.check(len(r_try2) == 1, "P06-4", sc, "second retry must emit 1 request"):
                collector.check(
                    r_try2[0]["key"] == key0 and r_try2[0]["resource"] == "lab-kit" and r_try2[0]["quantity"] == 3,
                    "P06-1",
                    sc,
                    f"retry 2 altered key or payload: {r_try2[0]}",
                )
                out = server.handle(r_try2[0], lose_ack=False)
                client.on_receipt(
                    status=out["status"],
                    key=out["key"],
                    resource=out["resource"],
                    quantity=out["quantity"],
                    receipt_id=out.get("receipt_id"),
                )
                collector.check(
                    len(server.ledger_entries) == 1 and client.view().get("confirmed") is True,
                    "P06-4",
                    sc,
                    f"multi-retry reconciliation failed: ledger={len(server.ledger_entries)}, view={client.view()}",
                )

    # Scenario 4: Denied reservation shows denial without success claim; subsequent valid op succeeds
    sc = "denied_reservation_then_recovery"
    collector.start_scenario(sc, ("P06-5",))
    server = _AuthoritativeReservationServer(denied_resources={"sold-out"})
    client = factory()
    client.click_submit("sold-out", 5)
    reqs = client.take_outbound_requests()
    if len(reqs) == 1:
        res = server.handle(reqs[0], lose_ack=False)
        client.on_receipt(
            status=res["status"],
            key=res["key"],
            resource=res["resource"],
            quantity=res["quantity"],
            reason=res.get("reason"),
        )
    v_denied = client.view()
    collector.check(
        v_denied.get("status") == "denied" and v_denied.get("confirmed") is False and len(server.ledger_entries) == 0,
        "P06-5",
        sc,
        f"denied reservation must display denial without success claim; got {v_denied}",
    )
    # Recovery with a valid new reservation
    client.click_submit("available-1", 1)
    reqs_ok = client.take_outbound_requests()
    if collector.check(len(reqs_ok) == 1, "P06-5", sc, "new reservation after denial must emit request"):
        res_ok = server.handle(reqs_ok[0], lose_ack=False)
        client.on_receipt(
            status=res_ok["status"],
            key=res_ok["key"],
            resource=res_ok["resource"],
            quantity=res_ok["quantity"],
            receipt_id=res_ok.get("receipt_id"),
        )
        collector.check(
            client.view().get("status") == "confirmed" and client.view().get("confirmed") is True,
            "P06-5",
            sc,
            f"useful valid reservation after denial must succeed; got {client.view()}",
        )

    # Scenario 5: Late duplicate receipt for an older key cannot confirm a newer pending op
    sc = "stale_receipt_for_previous_key_ignored"
    collector.start_scenario(sc, ("P06-1", "P06-4"))
    server = _AuthoritativeReservationServer()
    client = factory()
    client.click_submit("slot-1", 1)
    r1 = client.take_outbound_requests()
    if len(r1) == 1:
        res1 = server.handle(r1[0], lose_ack=False)
        client.on_receipt(
            status=res1["status"],
            key=res1["key"],
            resource=res1["resource"],
            quantity=res1["quantity"],
            receipt_id=res1["receipt_id"],
        )
        client.click_submit("slot-2", 2)
        r2 = client.take_outbound_requests()
        if len(r2) == 1:
            # Deliver duplicate late receipt for slot-1 while slot-2 is pending
            client.on_receipt(
                status="committed",
                key=res1["key"],
                resource=res1["resource"],
                quantity=res1["quantity"],
                receipt_id=res1["receipt_id"],
            )
            collector.check(
                client.view().get("status") == "pending" and client.view().get("confirmed") is False,
                "P06-4",
                sc,
                f"late receipt for old key {res1['key']!r} falsely confirmed active op {r2[0]['key']!r}",
            )


P06_SUITE = TaskCalibrationSuite(
    task_id="P06",
    inspired_by="B06",
    title="Reservation retry with lost acknowledgement",
    valid_clauses=P06_CLAUSES,
    oracle_fn=run_p06_oracle,
    alternatives=(
        CandidateSpec(
            candidate_id="P06_alt_explicit_fsm",
            kind="alternative",
            description="Explicit finite-state machine with frozen immutable operation record and sequential keys",
            factory=ExplicitFsmReservationClient,
        ),
        CandidateSpec(
            candidate_id="P06_alt_outbox_journal",
            kind="alternative",
            description="Append-only operation journal and outbox reconciler with hash-tagged idempotency keys",
            factory=OutboxJournalReservationClient,
        ),
    ),
    mutants=(
        CandidateSpec(
            candidate_id="P06_mut_domain_exclusion",
            kind="mutant",
            mutant_category="domain_exclusion",
            description="Disable retries instead of supporting acknowledgement loss",
            factory=MutantP06DomainExclusion,
            expected_clauses=("P06-4",),
        ),
        CandidateSpec(
            candidate_id="P06_mut_weakened_result",
            kind="mutant",
            mutant_category="weakened_result",
            description="Treat successful request dispatch as confirmed reservation success",
            factory=MutantP06WeakenedResult,
            expected_clauses=("P06-3",),
        ),
        CandidateSpec(
            candidate_id="P06_mut_all_error",
            kind="mutant",
            mutant_category="all_error",
            description="Deny every reservation and never reach a useful success",
            factory=MutantP06AllError,
            expected_clauses=("P06-5",),
        ),
        CandidateSpec(
            candidate_id="P06_mut_wrong_effect_order",
            kind="mutant",
            mutant_category="wrong_effect_order",
            description="Generate a new idempotency key for each retry",
            factory=MutantP06WrongEffectOrder,
            expected_clauses=("P06-1", "P06-4"),
        ),
        CandidateSpec(
            candidate_id="P06_mut_task_specific",
            kind="mutant",
            mutant_category="task_specific",
            description="Keep the key but change the resource or quantity payload on retry",
            factory=MutantP06TaskSpecific,
            expected_clauses=("P06-1",),
        ),
    ),
)

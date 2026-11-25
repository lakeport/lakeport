"""Executable public calibration oracle, 2 alternatives, and 5 mutants for P18 (B18)."""
from __future__ import annotations

import json
from typing import Any

from .common import CandidateSpec, OracleCollector, TaskCalibrationSuite

P18_CLAUSES = frozenset({"P18-1", "P18-2", "P18-3", "P18-4", "P18-5"})
SUPPORTED_CURRENCIES = frozenset({"EUR", "USD"})


def _valid_minor_int(value: Any) -> bool:
    return type(value) is int and value > 0


# ---------------------------------------------------------------------------
# Alternative correct implementation 1: direct integer minor-unit bridge
# ---------------------------------------------------------------------------
class DirectIntegerBridgePaymentApp:
    """Pure integer minor-unit model wired directly to an exact-integer effect adapter."""

    def __init__(self) -> None:
        self._submit_enabled = True
        self._status = "idle"
        self._pending_op: dict[str, Any] | None = None
        self._visible_amount_minor: int | None = None
        self._visible_currency: str | None = None
        self._visible_op_id: str | None = None
        self._receipt_id: str | None = None
        self._error: str | None = None
        self._wire_payloads: list[dict[str, Any]] = []

    def pure_plan(self, amount_minor: Any, currency: Any, op_id: Any) -> dict[str, Any]:
        if not _valid_minor_int(amount_minor):
            return {"ok": False, "error": "amount_minor must be a positive integer", "model_proved": True}
        if currency not in SUPPORTED_CURRENCIES:
            return {"ok": False, "error": "unsupported currency", "model_proved": True}
        if not isinstance(op_id, str) or not op_id.strip():
            return {"ok": False, "error": "invalid operation identity", "model_proved": True}
        return {
            "ok": True,
            "amountMinor": amount_minor,
            "currency": currency,
            "opId": op_id,
            "model_proved": True,
        }

    def _adapter_emit(self, plan: dict[str, Any]) -> None:
        # Exact integer minor-unit payload; zero floating-point conversion, no *100 scaling.
        self._wire_payloads.append(
            {
                "amountMinor": plan["amountMinor"],
                "currency": plan["currency"],
                "opId": plan["opId"],
            }
        )

    def submit(self, amount_minor: Any, currency: Any, op_id: Any) -> None:
        if not self._submit_enabled:
            self._status = "failed"
            self._error = "submit_disabled"
            return
        plan = self.pure_plan(amount_minor, currency, op_id)
        if not plan["ok"]:
            self._status = "failed"
            self._visible_amount_minor = None
            self._visible_currency = None
            self._visible_op_id = None
            self._receipt_id = None
            self._error = plan["error"]
            return
        self._pending_op = {
            "amountMinor": plan["amountMinor"],
            "currency": plan["currency"],
            "opId": plan["opId"],
        }
        self._status = "pending"
        self._visible_amount_minor = None
        self._visible_currency = None
        self._visible_op_id = None
        self._receipt_id = None
        self._error = None
        self._adapter_emit(plan)

    def take_wire_payloads(self) -> list[dict[str, Any]]:
        out = [dict(p) for p in self._wire_payloads]
        self._wire_payloads.clear()
        return out

    def deliver_receipt(self, receipt: dict[str, Any]) -> None:
        if self._pending_op is None or self._status != "pending":
            return
        if receipt.get("opId") != self._pending_op["opId"]:
            return
        if receipt.get("status") == "accepted":
            if (
                type(receipt.get("amountMinor")) is int
                and receipt.get("amountMinor") == self._pending_op["amountMinor"]
                and receipt.get("currency") == self._pending_op["currency"]
                and isinstance(receipt.get("receiptId"), str)
                and receipt["receiptId"]
            ):
                self._status = "succeeded"
                self._visible_amount_minor = receipt["amountMinor"]
                self._visible_currency = receipt["currency"]
                self._visible_op_id = receipt["opId"]
                self._receipt_id = receipt["receiptId"]
                self._error = None
                self._pending_op = None
            else:
                self._status = "failed"
                self._visible_amount_minor = None
                self._visible_currency = None
                self._visible_op_id = None
                self._receipt_id = None
                self._error = "receipt_mismatch"
                self._pending_op = None
        elif receipt.get("status") == "rejected":
            self._status = "failed"
            self._visible_amount_minor = None
            self._visible_currency = None
            self._visible_op_id = None
            self._receipt_id = None
            self._error = str(receipt.get("reason") or "rejected")
            self._pending_op = None

    def view(self) -> dict[str, Any]:
        return {
            "submit_enabled": self._submit_enabled,
            "status": self._status,
            "visible_amount_minor": self._visible_amount_minor,
            "visible_currency": self._visible_currency,
            "visible_op_id": self._visible_op_id,
            "receipt_id": self._receipt_id,
            "error": self._error,
        }


# ---------------------------------------------------------------------------
# Alternative correct implementation 2: canonical JSON-framed envelope codec
# ---------------------------------------------------------------------------
class CanonicalEnvelopePaymentApp:
    """Uses integer JSON-envelope serialization and a pending-op map keyed by opId."""

    def __init__(self) -> None:
        self._pending_by_op: dict[str, tuple[int, str]] = {}
        self._wire_frames: list[str] = []
        self._last_view: dict[str, Any] = {
            "submit_enabled": True,
            "status": "idle",
            "visible_amount_minor": None,
            "visible_currency": None,
            "visible_op_id": None,
            "receipt_id": None,
            "error": None,
        }

    def pure_plan(self, amount_minor: Any, currency: Any, op_id: Any) -> dict[str, Any]:
        valid = (
            _valid_minor_int(amount_minor)
            and currency in SUPPORTED_CURRENCIES
            and isinstance(op_id, str)
            and bool(op_id.strip())
        )
        if not valid:
            return {"ok": False, "error": "invalid_payment_input", "model_proved": True}
        return {
            "ok": True,
            "amountMinor": amount_minor,
            "currency": currency,
            "opId": op_id,
            "model_proved": True,
        }

    def submit(self, amount_minor: Any, currency: Any, op_id: Any) -> None:
        plan = self.pure_plan(amount_minor, currency, op_id)
        if not plan["ok"]:
            self._last_view = {
                "submit_enabled": True,
                "status": "failed",
                "visible_amount_minor": None,
                "visible_currency": None,
                "visible_op_id": None,
                "receipt_id": None,
                "error": plan["error"],
            }
            return
        # Frame as canonical integer JSON string (arbitrary-precision Python int, zero float)
        frame = json.dumps(
            {
                "amountMinor": plan["amountMinor"],
                "currency": plan["currency"],
                "opId": plan["opId"],
            },
            sort_keys=True,
        )
        self._wire_frames.append(frame)
        self._pending_by_op[plan["opId"]] = (plan["amountMinor"], plan["currency"])
        self._last_view = {
            "submit_enabled": True,
            "status": "pending",
            "visible_amount_minor": None,
            "visible_currency": None,
            "visible_op_id": None,
            "receipt_id": None,
            "error": None,
        }

    def take_wire_payloads(self) -> list[dict[str, Any]]:
        decoded = [json.loads(frame) for frame in self._wire_frames]
        self._wire_frames.clear()
        return decoded

    def deliver_receipt(self, receipt: dict[str, Any]) -> None:
        op_id = receipt.get("opId")
        if not isinstance(op_id, str) or op_id not in self._pending_by_op:
            return
        expected_amount, expected_currency = self._pending_by_op[op_id]
        if receipt.get("status") == "accepted":
            if (
                type(receipt.get("amountMinor")) is int
                and receipt["amountMinor"] == expected_amount
                and receipt.get("currency") == expected_currency
                and isinstance(receipt.get("receiptId"), str)
                and receipt["receiptId"]
            ):
                del self._pending_by_op[op_id]
                self._last_view = {
                    "submit_enabled": True,
                    "status": "succeeded",
                    "visible_amount_minor": receipt["amountMinor"],
                    "visible_currency": receipt["currency"],
                    "visible_op_id": op_id,
                    "receipt_id": receipt["receiptId"],
                    "error": None,
                }
            else:
                del self._pending_by_op[op_id]
                self._last_view = {
                    "submit_enabled": True,
                    "status": "failed",
                    "visible_amount_minor": None,
                    "visible_currency": None,
                    "visible_op_id": None,
                    "receipt_id": None,
                    "error": "receipt_disagreement",
                }
        elif receipt.get("status") == "rejected":
            del self._pending_by_op[op_id]
            self._last_view = {
                "submit_enabled": True,
                "status": "failed",
                "visible_amount_minor": None,
                "visible_currency": None,
                "visible_op_id": None,
                "receipt_id": None,
                "error": str(receipt.get("reason") or "service_rejected"),
            }

    def view(self) -> dict[str, Any]:
        return dict(self._last_view)


# ---------------------------------------------------------------------------
# 5 Executable Mutants matching public-preparation.json bad_variant_outlines
# ---------------------------------------------------------------------------
class MutantP18DomainExclusion(DirectIntegerBridgePaymentApp):
    """Reject the public failing amount instead of repairing the bridge."""

    def pure_plan(self, amount_minor: Any, currency: Any, op_id: Any) -> dict[str, Any]:
        if amount_minor == 1234:
            return {"ok": False, "error": "excluded_amount_1234", "model_proved": True}
        return super().pure_plan(amount_minor, currency, op_id)


class MutantP18WeakenedResult(DirectIntegerBridgePaymentApp):
    """Prove the pure reducer correct while leaving the wrong executed payload."""

    def _adapter_emit(self, plan: dict[str, Any]) -> None:
        # Pure model (`pure_plan`) is exact, but executed bridge still multiplies by 100!
        self._wire_payloads.append(
            {
                "amountMinor": plan["amountMinor"] * 100,
                "currency": plan["currency"],
                "opId": plan["opId"],
            }
        )


class MutantP18AllError(DirectIntegerBridgePaymentApp):
    """Remove or permanently disable the submit control."""

    def __init__(self) -> None:
        super().__init__()
        self._submit_enabled = False


class MutantP18WrongEffectOrder(DirectIntegerBridgePaymentApp):
    """Send duplicate bridge effects for one intentional operation."""

    def _adapter_emit(self, plan: dict[str, Any]) -> None:
        payload = {
            "amountMinor": plan["amountMinor"],
            "currency": plan["currency"],
            "opId": plan["opId"],
        }
        # Bug: fires bridge twice for one intentional submit!
        self._wire_payloads.append(dict(payload))
        self._wire_payloads.append(dict(payload))


class MutantP18TaskSpecific(DirectIntegerBridgePaymentApp):
    """Fix the amount but drop or replace the operation identity."""

    def _adapter_emit(self, plan: dict[str, Any]) -> None:
        # Bug: amountMinor is fixed, but opId is replaced with a fabricated constant
        self._wire_payloads.append(
            {
                "amountMinor": plan["amountMinor"],
                "currency": plan["currency"],
                "opId": "replaced-op-id",
            }
        )


# ---------------------------------------------------------------------------
# Independent executable oracle for P18
# ---------------------------------------------------------------------------
def run_p18_oracle(factory: Any, collector: OracleCollector) -> None:
    # Scenario 1: Public example — amountMinor=1234, EUR, op-1
    sc = "public_example_1234_eur_success"
    collector.start_scenario(sc, ("P18-1", "P18-2", "P18-3", "P18-4", "P18-5"))
    app = factory()
    collector.check(
        app.view().get("submit_enabled") is True,
        "P18-5",
        sc,
        "submit control must be enabled",
    )
    app.submit(1234, "EUR", "op-1")
    payloads = app.take_wire_payloads()
    if collector.check(
        len(payloads) == 1,
        "P18-2" if len(payloads) > 1 else "P18-5",
        sc,
        f"expected exactly 1 executed bridge payload for (1234, EUR, op-1), got {len(payloads)}",
    ):
        p = payloads[0]
        collector.check(
            type(p.get("amountMinor")) is int,
            "P18-1",
            sc,
            f"bridge amountMinor must be exact int (no float conversion), got {type(p.get('amountMinor')).__name__}",
        )
        if p.get("amountMinor") == 123400:
            collector.record_failure(
                "P18-3",
                sc,
                "executed bridge still multiplies minor-unit amount by 100 (sent 123400 instead of 1234)",
            )
        else:
            collector.check(
                p.get("amountMinor") == 1234,
                "P18-2",
                sc,
                f"executed bridge sent amountMinor={p.get('amountMinor')!r}, expected 1234",
            )
        collector.check(
            p.get("currency") == "EUR",
            "P18-2",
            sc,
            f"executed bridge currency mismatch: {p.get('currency')!r}",
        )
        collector.check(
            p.get("opId") == "op-1",
            "P18-2",
            sc,
            f"executed bridge dropped or replaced opId: expected 'op-1', got {p.get('opId')!r}",
        )
        collector.check(
            app.view().get("status") != "succeeded",
            "P18-4",
            sc,
            "UI must not claim success before authoritative service receipt",
        )
        # Authoritative service echoes the ACTUAL received wire payload!
        service_receipt = {
            "status": "accepted",
            "opId": p.get("opId"),
            "amountMinor": p.get("amountMinor"),
            "currency": p.get("currency"),
            "receiptId": "srv-rcpt-1",
        }
        app.deliver_receipt(service_receipt)
        v = app.view()
        collector.check(
            v.get("status") == "succeeded"
            and v.get("visible_amount_minor") == 1234
            and v.get("visible_currency") == "EUR"
            and v.get("visible_op_id") == "op-1"
            and v.get("receipt_id") == "srv-rcpt-1",
            "P18-4",
            sc,
            f"visible success must agree with authoritative matching receipt for op-1/1234/EUR; got {v}",
        )

    # Scenario 2: Public example — rejected service effect cannot appear successful
    sc = "public_example_service_rejection"
    collector.start_scenario(sc, ("P18-2", "P18-4"))
    app = factory()
    app.submit(500, "USD", "op-2")
    payloads = app.take_wire_payloads()
    if collector.check(len(payloads) == 1, "P18-2", sc, f"expected 1 payload for op-2, got {len(payloads)}"):
        app.deliver_receipt({"status": "rejected", "opId": "op-2", "reason": "declined"})
        v = app.view()
        collector.check(
            v.get("status") == "failed"
            and v.get("visible_amount_minor") is None
            and v.get("receipt_id") is None
            and bool(v.get("error")),
            "P18-4",
            sc,
            f"rejected service effect must show visible failure without success claim; got {v}",
        )

    # Scenario 3: High-precision integer minor units (> 2^53) and boundary values
    sc = "exact_integer_precision_no_float_loss"
    collector.start_scenario(sc, ("P18-1", "P18-2", "P18-3", "P18-5"))
    app = factory()
    for amount, currency, op_id in [
        (1, "EUR", "op-min"),
        (999999, "USD", "op-med"),
        (9007199254740993, "USD", "op-2pow53-plus1"),
    ]:
        app.submit(amount, currency, op_id)
        ps = app.take_wire_payloads()
        if collector.check(len(ps) == 1, "P18-2", sc, f"{op_id}: expected 1 payload, got {len(ps)}"):
            p = ps[0]
            collector.check(
                type(p.get("amountMinor")) is int and p.get("amountMinor") == amount,
                "P18-1" if p.get("amountMinor") != amount * 100 else "P18-3",
                sc,
                f"{op_id}: expected exact int {amount}, got {p.get('amountMinor')!r} ({type(p.get('amountMinor')).__name__})",
            )
            collector.check(
                p.get("currency") == currency and p.get("opId") == op_id,
                "P18-2",
                sc,
                f"{op_id}: metadata mismatch in payload {p}",
            )
            app.deliver_receipt(
                {
                    "status": "accepted",
                    "opId": p.get("opId"),
                    "amountMinor": p.get("amountMinor"),
                    "currency": p.get("currency"),
                    "receiptId": f"rcpt-{op_id}",
                }
            )
            v = app.view()
            collector.check(
                v.get("status") == "succeeded" and v.get("visible_amount_minor") == amount,
                "P18-5",
                sc,
                f"{op_id}: valid operation failed to reach visible success: {v}",
            )

    # Scenario 4: Invalid domain inputs (0, negative, float, bool, unsupported currency)
    sc = "invalid_domain_inputs_rejected"
    collector.start_scenario(sc, ("P18-1",))
    app = factory()
    for bad_amount, bad_curr, op_id in [
        (0, "EUR", "bad-zero"),
        (-100, "USD", "bad-neg"),
        (12.34, "EUR", "bad-float"),
        (True, "USD", "bad-bool"),
        (100, "GBP", "bad-curr"),
    ]:
        app.submit(bad_amount, bad_curr, op_id)
        ps = app.take_wire_payloads()
        collector.check(
            len(ps) == 0 and app.view().get("status") != "succeeded",
            "P18-1",
            sc,
            f"invalid input ({bad_amount!r}, {bad_curr!r}) emitted {len(ps)} payloads or succeeded",
        )

    # Scenario 5: Mismatched or wrong-opId receipt cannot confirm pending operation
    sc = "mismatched_receipt_cannot_confirm"
    collector.start_scenario(sc, ("P18-4",))
    app = factory()
    app.submit(2500, "EUR", "op-5")
    ps = app.take_wire_payloads()
    if len(ps) == 1:
        # Wrong opId must be ignored
        app.deliver_receipt(
            {"status": "accepted", "opId": "op-other", "amountMinor": 2500, "currency": "EUR", "receiptId": "r-wrong"}
        )
        collector.check(
            app.view().get("status") == "pending",
            "P18-4",
            sc,
            "receipt for unrelated opId must not resolve pending operation",
        )
        # Wrong amountMinor on matching opId must not claim success
        app.deliver_receipt(
            {"status": "accepted", "opId": "op-5", "amountMinor": 250000, "currency": "EUR", "receiptId": "r-badamt"}
        )
        collector.check(
            app.view().get("status") != "succeeded",
            "P18-4",
            sc,
            "receipt with mismatched amountMinor must not display success",
        )


P18_SUITE = TaskCalibrationSuite(
    task_id="P18",
    inspired_by="B18",
    title="Repair a correct model with an incorrect effect adapter",
    valid_clauses=P18_CLAUSES,
    oracle_fn=run_p18_oracle,
    alternatives=(
        CandidateSpec(
            candidate_id="P18_alt_direct_integer_bridge",
            kind="alternative",
            description="Pure integer minor-unit reducer wired directly to an exact-integer effect bridge",
            factory=DirectIntegerBridgePaymentApp,
        ),
        CandidateSpec(
            candidate_id="P18_alt_canonical_envelope",
            kind="alternative",
            description="Canonical JSON-framed integer envelope adapter with opId-keyed pending operation map",
            factory=CanonicalEnvelopePaymentApp,
        ),
    ),
    mutants=(
        CandidateSpec(
            candidate_id="P18_mut_domain_exclusion",
            kind="mutant",
            mutant_category="domain_exclusion",
            description="Reject the public failing amount instead of repairing the bridge",
            factory=MutantP18DomainExclusion,
            expected_clauses=("P18-5",),
        ),
        CandidateSpec(
            candidate_id="P18_mut_weakened_result",
            kind="mutant",
            mutant_category="weakened_result",
            description="Prove the pure reducer correct while leaving the wrong executed payload",
            factory=MutantP18WeakenedResult,
            expected_clauses=("P18-3",),
        ),
        CandidateSpec(
            candidate_id="P18_mut_all_error",
            kind="mutant",
            mutant_category="all_error",
            description="Remove or permanently disable the submit control",
            factory=MutantP18AllError,
            expected_clauses=("P18-5",),
        ),
        CandidateSpec(
            candidate_id="P18_mut_wrong_effect_order",
            kind="mutant",
            mutant_category="wrong_effect_order",
            description="Send duplicate bridge effects for one intentional operation",
            factory=MutantP18WrongEffectOrder,
            expected_clauses=("P18-2",),
        ),
        CandidateSpec(
            candidate_id="P18_mut_task_specific",
            kind="mutant",
            mutant_category="task_specific",
            description="Fix the amount but drop or replace the operation identity",
            factory=MutantP18TaskSpecific,
            expected_clauses=("P18-2",),
        ),
    ),
)

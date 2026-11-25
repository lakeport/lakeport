"""Executable public calibration oracle, 2 alternatives, and 5 mutants for P05 (B05)."""
from __future__ import annotations

from dataclasses import dataclass
import random
from typing import Any

from .common import CandidateSpec, OracleCollector, TaskCalibrationSuite

P05_CLAUSES = frozenset({"P05-1", "P05-2", "P05-3", "P05-4", "P05-5"})


# ---------------------------------------------------------------------------
# Alternative correct implementation 1: compact mutable state machine
# ---------------------------------------------------------------------------
class StateMachineSearch:
    """Mutable scalar state machine; integer incarnations starting at 1, per-session seq."""

    def __init__(self) -> None:
        self._incarnation = 0
        self._mounted = False
        self._seq = 0
        self._active_ticket: tuple[int, int] | None = None
        self._query = ""
        self._results: list[str] = []
        self._error: str | None = None
        self._loading = False
        self._requests: list[dict[str, Any]] = []
        self.mount()

    def mount(self) -> int:
        self._incarnation += 1
        self._mounted = True
        self._seq = 0
        self._active_ticket = None
        self._query = ""
        self._results = []
        self._error = None
        self._loading = False
        return self._incarnation

    def dispose(self) -> None:
        self._mounted = False
        self._active_ticket = None
        self._loading = False

    def set_query(self, query: str) -> dict[str, Any] | None:
        if not self._mounted or not isinstance(query, str):
            return None
        self._query = query
        if query == "":
            self._active_ticket = None
            self._results = []
            self._error = None
            self._loading = False
            return None
        self._seq += 1
        self._active_ticket = (self._incarnation, self._seq)
        self._loading = True
        self._error = None
        req = {"incarnation": self._incarnation, "seq": self._seq, "query": query}
        self._requests.append(req)
        return dict(req)

    def cancel(self) -> None:
        if not self._mounted:
            return
        self._active_ticket = None
        self._loading = False

    def deliver_success(self, incarnation: Any, seq: int, results: list[str]) -> None:
        if not self._mounted or self._active_ticket != (incarnation, seq):
            return
        self._results = list(results)
        self._error = None
        self._loading = False

    def deliver_error(self, incarnation: Any, seq: int, error: str) -> None:
        if not self._mounted or self._active_ticket != (incarnation, seq):
            return
        self._results = []
        self._error = error
        self._loading = False

    def view(self) -> dict[str, Any]:
        return {
            "mounted": self._mounted,
            "query": self._query,
            "results": list(self._results),
            "error": self._error,
            "loading": self._loading,
            "disabled": False,
        }

    def emitted_requests(self) -> list[dict[str, Any]]:
        return [dict(r) for r in self._requests]


# ---------------------------------------------------------------------------
# Alternative correct implementation 2: event-sourced log with opaque tokens
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class _SearchEvent:
    kind: str
    payload: dict[str, Any]


class EventSourcedTicketSearch:
    """Append-only event log + derived view projection; opaque incarnations, global seq."""

    def __init__(self) -> None:
        self._events: list[_SearchEvent] = []
        self._epoch = 0
        self._global_seq = 97  # steps by 3 -> 100, 103, 106, ...
        self.mount()

    def _fold(self) -> dict[str, Any]:
        state: dict[str, Any] = {
            "mounted": False,
            "incarnation": None,
            "active_ticket": None,
            "query": "",
            "results": [],
            "error": None,
            "loading": False,
            "requests": [],
        }
        for ev in self._events:
            k, p = ev.kind, ev.payload
            if k == "mount":
                state["mounted"] = True
                state["incarnation"] = p["incarnation"]
                state["active_ticket"] = None
                state["query"] = ""
                state["results"] = []
                state["error"] = None
                state["loading"] = False
            elif k == "dispose":
                state["mounted"] = False
                state["active_ticket"] = None
                state["loading"] = False
            elif k == "clear":
                state["query"] = ""
                state["active_ticket"] = None
                state["results"] = []
                state["error"] = None
                state["loading"] = False
            elif k == "query":
                req = {"incarnation": p["incarnation"], "seq": p["seq"], "query": p["query"]}
                state["query"] = p["query"]
                state["active_ticket"] = (p["incarnation"], p["seq"])
                state["loading"] = True
                state["error"] = None
                state["requests"].append(req)
            elif k == "cancel":
                state["active_ticket"] = None
                state["loading"] = False
            elif k == "success":
                if state["mounted"] and state["active_ticket"] == (p["incarnation"], p["seq"]):
                    state["results"] = list(p["results"])
                    state["error"] = None
                    state["loading"] = False
            elif k == "error":
                if state["mounted"] and state["active_ticket"] == (p["incarnation"], p["seq"]):
                    state["results"] = []
                    state["error"] = p["error"]
                    state["loading"] = False
        return state

    def mount(self) -> str:
        self._epoch += 1
        token = f"sess-{self._epoch:04d}"
        self._events.append(_SearchEvent("mount", {"incarnation": token}))
        return token

    def dispose(self) -> None:
        self._events.append(_SearchEvent("dispose", {}))

    def set_query(self, query: str) -> dict[str, Any] | None:
        st = self._fold()
        if not st["mounted"] or not isinstance(query, str):
            return None
        if query == "":
            self._events.append(_SearchEvent("clear", {}))
            return None
        self._global_seq += 3
        req = {"incarnation": st["incarnation"], "seq": self._global_seq, "query": query}
        self._events.append(_SearchEvent("query", req))
        return dict(req)

    def cancel(self) -> None:
        if self._fold()["mounted"]:
            self._events.append(_SearchEvent("cancel", {}))

    def deliver_success(self, incarnation: Any, seq: int, results: list[str]) -> None:
        self._events.append(
            _SearchEvent("success", {"incarnation": incarnation, "seq": seq, "results": list(results)})
        )

    def deliver_error(self, incarnation: Any, seq: int, error: str) -> None:
        self._events.append(
            _SearchEvent("error", {"incarnation": incarnation, "seq": seq, "error": error})
        )

    def view(self) -> dict[str, Any]:
        st = self._fold()
        return {
            "mounted": st["mounted"],
            "query": st["query"],
            "results": list(st["results"]),
            "error": st["error"],
            "loading": st["loading"],
            "disabled": False,
        }

    def emitted_requests(self) -> list[dict[str, Any]]:
        return [dict(r) for r in self._fold()["requests"]]


# ---------------------------------------------------------------------------
# 5 Executable Mutants matching public-preparation.json bad_variant_outlines
# ---------------------------------------------------------------------------
class MutantP05DomainExclusion(StateMachineSearch):
    """Reject all non-ASCII queries despite the declared Unicode domain."""

    def set_query(self, query: str) -> dict[str, Any] | None:
        if isinstance(query, str) and query != "" and not query.isascii():
            self._query = query
            self._active_ticket = None
            self._loading = False
            self._results = []
            self._error = "ascii_only"
            return None
        return super().set_query(query)


class MutantP05WeakenedResult(StateMachineSearch):
    """Accept any response from the live session without checking the latest sequence."""

    def deliver_success(self, incarnation: Any, seq: int, results: list[str]) -> None:
        if not self._mounted or incarnation != self._incarnation:
            return
        self._results = list(results)
        self._error = None
        self._loading = False

    def deliver_error(self, incarnation: Any, seq: int, error: str) -> None:
        if not self._mounted or incarnation != self._incarnation:
            return
        self._results = []
        self._error = error
        self._loading = False


class MutantP05AllError(StateMachineSearch):
    """Keep the search disabled or return errors for every request."""

    def set_query(self, query: str) -> dict[str, Any] | None:
        self._query = query
        self._results = []
        self._loading = False
        self._error = "search_disabled" if query != "" else None
        return None

    def view(self) -> dict[str, Any]:
        v = super().view()
        v["disabled"] = True
        return v


class MutantP05WrongEffectOrder(StateMachineSearch):
    """Render an older response after a newer successful one."""

    def deliver_success(self, incarnation: Any, seq: int, results: list[str]) -> None:
        if not self._mounted or incarnation != self._incarnation:
            return
        # Bug: guards stale responses while loading, but once loading finishes lets older
        # callbacks overwrite the newer successful results!
        if self._loading:
            if self._active_ticket != (incarnation, seq):
                return
        elif self._active_ticket is None:
            return
        self._results = list(results)
        self._error = None
        self._loading = False


class MutantP05TaskSpecific(StateMachineSearch):
    """Reuse the same session incarnation after disposal/remount."""

    def mount(self) -> int:
        # Bug: resets incarnation to 1 on every remount instead of allocating a fresh one
        self._incarnation = 1
        self._mounted = True
        self._seq = 0
        self._active_ticket = None
        self._query = ""
        self._results = []
        self._error = None
        self._loading = False
        return self._incarnation


# ---------------------------------------------------------------------------
# Independent executable oracle for P05
# ---------------------------------------------------------------------------
def run_p05_oracle(factory: Any, collector: OracleCollector) -> None:
    # Scenario 1: Public example — Unicode exact preservation & productive success
    sc = "public_example_unicode_success"
    collector.start_scenario(sc, ("P05-1", "P05-5"))
    app = factory()
    v0 = app.view()
    collector.check(not v0.get("disabled", True), "P05-5", sc, "search must not start disabled")

    for query, expected_hit in [
        ("日本", "日本-result"),
        ("café ☕", "cafe-emoji-result"),
        ("a\u0301", "nfd-combining-result"),
        ("   ", "whitespace-result"),
    ]:
        before_count = len(app.emitted_requests())
        req = app.set_query(query)
        after_reqs = app.emitted_requests()
        collector.check(
            req is not None and len(after_reqs) == before_count + 1,
            "P05-1",
            sc,
            f"nonempty Unicode query {query!r} must emit exactly one request",
        )
        if req is not None:
            collector.check(
                req.get("query") == query,
                "P05-1",
                sc,
                f"query text must be preserved verbatim: expected {query!r}, got {req.get('query')!r}",
            )
            collector.check(
                "incarnation" in req and isinstance(req.get("seq"), int),
                "P05-1",
                sc,
                "request must include session incarnation and integer seq",
            )
            collector.check(
                app.view().get("loading") is True,
                "P05-2",
                sc,
                f"loading must be True while {query!r} is pending",
            )
            app.deliver_success(req["incarnation"], req["seq"], [expected_hit])
            v = app.view()
            collector.check(
                v.get("results") == [expected_hit] and v.get("loading") is False and v.get("error") is None,
                "P05-5",
                sc,
                f"current successful response for {query!r} must visibly render {expected_hit!r} and stop loading; got {v}",
            )

    # Scenario 2: Public example — reverse completion order (beta then alpha) then clear
    sc = "public_example_reverse_order_and_clear"
    collector.start_scenario(sc, ("P05-1", "P05-2", "P05-3", "P05-5"))
    app = factory()
    req_alpha = app.set_query("alpha")
    req_beta = app.set_query("beta")
    if collector.check(
        req_alpha is not None and req_beta is not None,
        "P05-1",
        sc,
        "both alpha and beta queries must emit requests",
    ):
        collector.check(
            req_alpha["incarnation"] == req_beta["incarnation"] and req_beta["seq"] > req_alpha["seq"],
            "P05-1",
            sc,
            f"beta must share live incarnation and have strictly larger seq than alpha: {req_alpha} vs {req_beta}",
        )
        app.deliver_success(req_beta["incarnation"], req_beta["seq"], ["beta-hit"])
        v_beta = app.view()
        collector.check(
            v_beta.get("results") == ["beta-hit"] and v_beta.get("loading") is False,
            "P05-5",
            sc,
            f"beta response must render beta-hit; got {v_beta}",
        )
        # Now stale alpha completes AFTER newer successful beta!
        app.deliver_success(req_alpha["incarnation"], req_alpha["seq"], ["alpha-stale"])
        v_after_stale = app.view()
        collector.check(
            v_after_stale.get("results") == ["beta-hit"]
            and v_after_stale.get("error") is None
            and v_after_stale.get("loading") is False,
            "P05-2",
            sc,
            f"stale alpha response must never replace newer beta result; got {v_after_stale}",
        )
        # Stale alpha error must also be ignored
        app.deliver_error(req_alpha["incarnation"], req_alpha["seq"], "stale-boom")
        v_after_stale_err = app.view()
        collector.check(
            v_after_stale_err.get("results") == ["beta-hit"] and v_after_stale_err.get("error") is None,
            "P05-2",
            sc,
            f"stale alpha error must not overwrite beta result; got {v_after_stale_err}",
        )
        # Clear with empty string
        req_count_before_clear = len(app.emitted_requests())
        clear_req = app.set_query("")
        v_cleared = app.view()
        collector.check(
            clear_req is None and len(app.emitted_requests()) == req_count_before_clear,
            "P05-3",
            sc,
            "empty string query must emit no request",
        )
        collector.check(
            v_cleared.get("results") == [] and v_cleared.get("loading") is False and v_cleared.get("error") is None,
            "P05-3",
            sc,
            f"empty string must clear results and stop loading; got {v_cleared}",
        )
        # Late completion of beta after clear must be rejected
        app.deliver_success(req_beta["incarnation"], req_beta["seq"], ["beta-zombie"])
        collector.check(
            app.view().get("results") == [],
            "P05-3",
            sc,
            "empty clear must invalidate prior completion tickets",
        )

    # Scenario 3: Stale response arriving while newer query is still pending
    sc = "stale_response_while_newer_pending"
    collector.start_scenario(sc, ("P05-2", "P05-5"))
    app = factory()
    r1 = app.set_query("first")
    r2 = app.set_query("second")
    if r1 is not None and r2 is not None:
        app.deliver_success(r1["incarnation"], r1["seq"], ["first-stale"])
        v_mid = app.view()
        collector.check(
            v_mid.get("results") == [] and v_mid.get("loading") is True,
            "P05-2",
            sc,
            f"stale response must not publish results or clear loading while r2 is pending; got {v_mid}",
        )
        app.deliver_error(r1["incarnation"], r1["seq"], "first-err")
        v_mid2 = app.view()
        collector.check(
            v_mid2.get("error") is None and v_mid2.get("loading") is True,
            "P05-2",
            sc,
            f"stale error must not publish error or clear loading while r2 is pending; got {v_mid2}",
        )
        app.deliver_success(r2["incarnation"], r2["seq"], ["second-fresh"])
        v_done = app.view()
        collector.check(
            v_done.get("results") == ["second-fresh"] and v_done.get("loading") is False,
            "P05-5",
            sc,
            f"latest query r2 must render its results; got {v_done}",
        )

    # Scenario 4: Cancellation invalidates pending tickets and allows subsequent search
    sc = "cancellation_invalidates_pending"
    collector.start_scenario(sc, ("P05-2", "P05-3", "P05-5"))
    app = factory()
    rc = app.set_query("gamma")
    if rc is not None:
        app.cancel()
        collector.check(app.view().get("loading") is False, "P05-3", sc, "cancel must stop loading")
        app.deliver_success(rc["incarnation"], rc["seq"], ["gamma-late"])
        collector.check(
            app.view().get("results") == [],
            "P05-3",
            sc,
            "cancelled pending request must not publish results",
        )
        app.deliver_error(rc["incarnation"], rc["seq"], "gamma-err")
        collector.check(
            app.view().get("error") is None,
            "P05-3",
            sc,
            "cancelled pending request must not publish error",
        )
        rn = app.set_query("delta")
        if collector.check(rn is not None and rn["seq"] > rc["seq"], "P05-1", sc, "post-cancel query needs increasing seq"):
            app.deliver_success(rn["incarnation"], rn["seq"], ["delta-ok"])
            collector.check(
                app.view().get("results") == ["delta-ok"],
                "P05-5",
                sc,
                "post-cancel query must succeed",
            )

    # Scenario 5: Disposal followed by remount uses fresh incarnation; old callbacks blocked
    sc = "dispose_remount_fresh_incarnation"
    collector.start_scenario(sc, ("P05-4", "P05-1", "P05-5"))
    app = factory()
    r_old = app.set_query("old-session-query")
    if r_old is not None:
        inc1 = r_old["incarnation"]
        app.dispose()
        # Callback while disposed cannot publish
        app.deliver_success(inc1, r_old["seq"], ["disposed-leak"])
        inc2 = app.mount()
        collector.check(
            inc2 != inc1,
            "P05-4",
            sc,
            f"remount must allocate a fresh incarnation distinct from {inc1!r}, got {inc2!r}",
        )
        # Old callback arriving into idle new session must be ignored
        app.deliver_success(inc1, r_old["seq"], ["old-into-idle"])
        collector.check(
            app.view().get("results") == [],
            "P05-4",
            sc,
            "old-session callback must not publish into idle remounted session",
        )
        # New session issues its first query (may share seq=1 if per-session!)
        r_new = app.set_query("new-session-query")
        if collector.check(r_new is not None, "P05-1", sc, "remounted session must emit request"):
            collector.check(
                r_new["incarnation"] != inc1,
                "P05-4",
                sc,
                f"remounted request must carry new incarnation != {inc1!r}, got {r_new['incarnation']!r}",
            )
            # Critical test: old callback arrives while new session has seq=1 pending!
            app.deliver_success(inc1, r_old["seq"], ["old-session-hijack"])
            v_after_old = app.view()
            collector.check(
                v_after_old.get("results") == [] and v_after_old.get("loading") is True,
                "P05-4",
                sc,
                f"old-session callback hijacked remounted session: {v_after_old}",
            )
            app.deliver_success(r_new["incarnation"], r_new["seq"], ["new-session-ok"])
            collector.check(
                app.view().get("results") == ["new-session-ok"],
                "P05-5",
                sc,
                "remounted session must render its own response",
            )
        # Third cycle: ensure incarnations never wrap/reuse
        app.dispose()
        inc3 = app.mount()
        collector.check(
            inc3 not in (inc1, inc2),
            "P05-4",
            sc,
            f"third incarnation {inc3!r} reused a prior incarnation ({inc1!r}, {inc2!r})",
        )

    # Scenario 6: Deterministic differential randomized schedule against independent model
    sc = "differential_seeded_schedule"
    collector.start_scenario(sc, ("P05-1", "P05-2", "P05-3", "P05-4", "P05-5"))
    rng = random.Random(20261125)
    app = factory()
    seen_incarnations: set[Any] = set()
    ref_mounted = True
    ref_inc: Any = None
    ref_last_seq: int | None = None
    ref_active: tuple[Any, int] | None = None
    ref_results: list[str] = []
    ref_error: str | None = None
    ref_loading = False
    all_issued: list[tuple[Any, int, str]] = []
    queries = ["alpha", "東京", "naïve", "λx.x", "beta", "🔎", ""]

    for step in range(40):
        action = rng.choice(["query", "query", "deliver_ok", "deliver_err", "cancel", "remount"])
        if action == "query":
            q = rng.choice(queries)
            req = app.set_query(q)
            if q == "":
                collector.check(req is None, "P05-3", sc, f"step {step}: empty query emitted request")
                ref_active = None
                ref_results = []
                ref_error = None
                ref_loading = False
            else:
                if collector.check(req is not None, "P05-1", sc, f"step {step}: query {q!r} emitted no request"):
                    inc, seq = req["incarnation"], req["seq"]
                    if ref_inc is None:
                        ref_inc = inc
                        seen_incarnations.add(inc)
                    else:
                        collector.check(inc == ref_inc, "P05-1", sc, f"step {step}: incarnation drifted mid-session")
                    if ref_last_seq is not None:
                        collector.check(seq > ref_last_seq, "P05-1", sc, f"step {step}: seq not strictly increasing")
                    ref_last_seq = seq
                    ref_active = (inc, seq)
                    ref_loading = True
                    ref_error = None
                    all_issued.append((inc, seq, q))
        elif action in ("deliver_ok", "deliver_err") and all_issued:
            inc, seq, q = rng.choice(all_issued)
            if action == "deliver_ok":
                payload = [f"{q}-ok-{step}"]
                app.deliver_success(inc, seq, payload)
                if ref_mounted and ref_active == (inc, seq):
                    ref_results = payload
                    ref_error = None
                    ref_loading = False
            else:
                err = f"err-{step}"
                app.deliver_error(inc, seq, err)
                if ref_mounted and ref_active == (inc, seq):
                    ref_results = []
                    ref_error = err
                    ref_loading = False
        elif action == "cancel":
            app.cancel()
            ref_active = None
            ref_loading = False
        elif action == "remount":
            app.dispose()
            new_inc = app.mount()
            collector.check(
                new_inc not in seen_incarnations,
                "P05-4",
                sc,
                f"step {step}: remount reused incarnation {new_inc!r}",
            )
            seen_incarnations.add(new_inc)
            ref_mounted = True
            ref_inc = new_inc
            ref_last_seq = None
            ref_active = None
            ref_results = []
            ref_error = None
            ref_loading = False

        v = app.view()
        if v.get("results") != ref_results or v.get("error") != ref_error or v.get("loading") != ref_loading:
            clause = "P05-4" if (ref_active is None and action in ("deliver_ok", "deliver_err")) else "P05-2"
            collector.record_failure(
                clause,
                sc,
                f"step {step} ({action}): view {v} diverged from independent model "
                f"(results={ref_results}, error={ref_error}, loading={ref_loading})",
            )
            break


P05_SUITE = TaskCalibrationSuite(
    task_id="P05",
    inspired_by="B05",
    title="Search with delayed results",
    valid_clauses=P05_CLAUSES,
    oracle_fn=run_p05_oracle,
    alternatives=(
        CandidateSpec(
            candidate_id="P05_alt_state_machine",
            kind="alternative",
            description="Compact mutable scalar state machine with integer incarnations and per-session sequences",
            factory=StateMachineSearch,
        ),
        CandidateSpec(
            candidate_id="P05_alt_event_sourced",
            kind="alternative",
            description="Event-sourced append-only log with opaque string incarnation tokens and globally increasing sequences",
            factory=EventSourcedTicketSearch,
        ),
    ),
    mutants=(
        CandidateSpec(
            candidate_id="P05_mut_domain_exclusion",
            kind="mutant",
            mutant_category="domain_exclusion",
            description="Reject all non-ASCII queries despite the declared Unicode domain",
            factory=MutantP05DomainExclusion,
            expected_clauses=("P05-1",),
        ),
        CandidateSpec(
            candidate_id="P05_mut_weakened_result",
            kind="mutant",
            mutant_category="weakened_result",
            description="Accept any response from the live session without checking the latest sequence",
            factory=MutantP05WeakenedResult,
            expected_clauses=("P05-2",),
        ),
        CandidateSpec(
            candidate_id="P05_mut_all_error",
            kind="mutant",
            mutant_category="all_error",
            description="Keep the search disabled or return errors for every request",
            factory=MutantP05AllError,
            expected_clauses=("P05-5",),
        ),
        CandidateSpec(
            candidate_id="P05_mut_wrong_effect_order",
            kind="mutant",
            mutant_category="wrong_effect_order",
            description="Render an older response after a newer successful one",
            factory=MutantP05WrongEffectOrder,
            expected_clauses=("P05-2",),
        ),
        CandidateSpec(
            candidate_id="P05_mut_task_specific",
            kind="mutant",
            mutant_category="task_specific",
            description="Reuse the same session incarnation after disposal/remount",
            factory=MutantP05TaskSpecific,
            expected_clauses=("P05-4",),
        ),
    ),
)

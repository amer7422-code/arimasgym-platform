#!/usr/bin/env python3
"""Phase 1A verification.

1. The synchronous-dependency graph between domains is acyclic.
2. Every domain code D01..D24 appears in deliverables A, B and D.

Usage: python3 -I tools/check_domain_graph.py [--graph-only] [docs_dir]
"""

import pathlib
import sys

NAMES = {
    "D01": "Identity and Authentication",
    "D02": "Tenant and Branch Management (+Platform Kernel, Platform Billing)",
    "D03": "RBAC and Permissions",
    "D04": "CRM and Leads",
    "D05": "Memberships",
    "D06": "Access Control",
    "D07": "Reception",
    "D08": "Financial Management",
    "D09": "Accounting Ledger",
    "D10": "POS",
    "D11": "Inventory",
    "D12": "Procurement",
    "D13": "Classes and Bookings",
    "D14": "Trainer Management",
    "D15": "Fitness and Workouts",
    "D16": "Nutrition",
    "D17": "Rehabilitation Clinic",
    "D18": "HR and Payroll",
    "D19": "Notifications and Automation",
    "D20": "Analytics and Reporting",
    "D21": "AI Services",
    "D22": "Edge Synchronization",
    "D23": "Device Management",
    "D24": "Facility and Asset Management (PROPOSED)",
}

# "X": [Y, ...] means X synchronously depends on Y (calls Y's published interface).
# Event subscriptions are NOT edges.
DEPS = {
    "D02": [],
    "D01": ["D02"],
    "D03": ["D02", "D01"],
    "D09": ["D02"],
    "D23": ["D02"],
    "D24": ["D02"],
    "D05": ["D02", "D01", "D03"],
    "D04": ["D02", "D01", "D03", "D05"],
    "D11": ["D02", "D03", "D09"],
    "D08": ["D02", "D03", "D09", "D05", "D04"],
    "D10": ["D02", "D03", "D08", "D11"],
    "D12": ["D02", "D03", "D11"],
    "D18": ["D02", "D01", "D03", "D09"],
    "D14": ["D02", "D03", "D18", "D05"],
    "D13": ["D02", "D03", "D05", "D24", "D14"],
    "D15": ["D02", "D03", "D05", "D14"],
    "D16": ["D02", "D03", "D05", "D14"],
    "D17": ["D02", "D03", "D05", "D13", "D18"],
    "D06": ["D02", "D03", "D05", "D23"],
    "D07": ["D02", "D03", "D05", "D06", "D13", "D08", "D24"],
    "D22": ["D02", "D23", "D06"],
    "D19": ["D02", "D01"],
    "D20": ["D02", "D03"],
    "D21": ["D02", "D03", "D20"],
}


def check_graph():
    assert set(DEPS) == set(NAMES), "domain set mismatch"
    for d, ds in DEPS.items():
        for x in ds:
            assert x in NAMES, f"{d} depends on unknown {x}"
    state, order = {}, []

    def visit(n, path):
        if state.get(n) == 1:
            raise SystemExit("CYCLE: " + " -> ".join(path + [n]))
        if state.get(n) == 2:
            return
        state[n] = 1
        for m in DEPS[n]:
            visit(m, path + [n])
        state[n] = 2
        order.append(n)

    for n in sorted(DEPS):
        visit(n, [])
    layer = {}
    for n in order:
        layer[n] = 0 if not DEPS[n] else 1 + max(layer[m] for m in DEPS[n])
    edges = sum(len(v) for v in DEPS.values())
    print(f"GRAPH OK: {len(DEPS)} domains, {edges} sync edges, acyclic")
    for lv in sorted(set(layer.values())):
        members = sorted(k for k, v in layer.items() if v == lv)
        print(f"  layer {lv}: " + ", ".join(members))


def check_coverage(docs):
    ok = True
    for prefix in ("A-", "B-", "D-"):
        files = sorted(docs.glob(prefix + "*.md"))
        if not files:
            print(f"COVERAGE: no file for {prefix}*  (not written yet)")
            ok = False
            continue
        text = files[0].read_text(encoding="utf-8")
        missing = [c for c in NAMES if c not in text]
        if missing:
            print(f"COVERAGE {files[0].name}: MISSING {missing}")
            ok = False
        else:
            print(f"COVERAGE {files[0].name}: all 24 domain codes present")
    return ok


if __name__ == "__main__":
    check_graph()
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--graph-only" not in sys.argv:
        base = (
            pathlib.Path(args[0])
            if args
            else pathlib.Path(__file__).resolve().parent.parent
        )
        sys.exit(0 if check_coverage(base) else 1)

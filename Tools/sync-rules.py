#!/usr/bin/env python3
"""Generate Sources/GeneratedRules.swift and docs/rules.generated.js from rules.json."""
import hashlib
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RULES_JSON = ROOT / "rules.json"
SWIFT_OUT = ROOT / "Sources" / "GeneratedRules.swift"
JS_OUT = ROOT / "docs" / "rules.generated.js"


def swift_str(value: str) -> str:
    return json.dumps(value, ensure_ascii=False)


def main() -> None:
    raw = RULES_JSON.read_text(encoding="utf-8")
    data = json.loads(raw)
    sha256 = hashlib.sha256(raw.encode("utf-8")).hexdigest()

    # 1. docs/rules.generated.js
    js_content = (
        "// Auto-generated from rules.json by Tools/sync-rules.py. Do not edit manually.\n"
        f"const MAC_OVERSEAS_RULES_SHA256 = {json.dumps(sha256)};\n"
        f"const MAC_OVERSEAS_RULES = {json.dumps(data, ensure_ascii=False, indent=2)};\n"
        "if (typeof globalThis !== 'undefined') {\n"
        "  globalThis.MAC_OVERSEAS_RULES = MAC_OVERSEAS_RULES;\n"
        "  globalThis.MAC_OVERSEAS_RULES_SHA256 = MAC_OVERSEAS_RULES_SHA256;\n"
        "}\n"
    )
    if not JS_OUT.exists() or JS_OUT.read_text(encoding="utf-8") != js_content:
        JS_OUT.write_text(js_content, encoding="utf-8")

    # 2. Sources/GeneratedRules.swift
    lines = [
        "// Auto-generated from rules.json by Tools/sync-rules.py. Do not edit manually.",
        "import Foundation",
        "",
        "struct RuleEntrySpec: Equatable {",
        "    let type: String",
        "    let value: String",
        "    let policy: String?",
        "}",
        "",
        "struct RuleSectionSpec: Equatable {",
        "    let id: String",
        "    let title: String",
        "    let titleJa: String",
        "    let titleEn: String",
        "    let scenarios: Set<ScenarioID>",
        "    let rules: [RuleEntrySpec]",
        "}",
        "",
        "enum SharedRuleCatalog {",
        f"    static let sha256 = {swift_str(sha256)}",
        "    static let sections: [RuleSectionSpec] = [",
    ]
    for sec in data["sections"]:
        sc_list = ", ".join(f'ScenarioID(rawValue: {swift_str(s)})!' for s in sec["scenarios"])
        title_ja = sec.get("titleJa", sec["title"])
        title_en = sec.get("titleEn", sec["title"])
        lines.append("        RuleSectionSpec(")
        lines.append(f"            id: {swift_str(sec['id'])},")
        lines.append(f"            title: {swift_str(sec['title'])},")
        lines.append(f"            titleJa: {swift_str(title_ja)},")
        lines.append(f"            titleEn: {swift_str(title_en)},")
        lines.append(f"            scenarios: [{sc_list}],")
        lines.append("            rules: [")
        for r in sec["rules"]:
            pol = swift_str(r["policy"]) if r.get("policy") else "nil"
            lines.append(f"                RuleEntrySpec(type: {swift_str(r['type'])}, value: {swift_str(r['value'])}, policy: {pol}),")
        lines.append("            ]")
        lines.append("        ),")
    lines.append("    ]")
    procs = ", ".join(swift_str(p) for p in data["aiProcesses"])
    fip = ", ".join(swift_str(p) for p in data["mihomoFakeIPFilter"])
    lines.append(f"    static let aiProcesses: [String] = [{procs}]")
    lines.append(f"    static let mihomoFakeIPFilter: [String] = [{fip}]")
    lines.append("}")
    lines.append("")
    # Identical rules may be in use by another build. Preserve the file timestamp.
    swift_content = "\n".join(lines)
    if not SWIFT_OUT.exists() or SWIFT_OUT.read_text(encoding="utf-8") != swift_content:
        SWIFT_OUT.write_text(swift_content, encoding="utf-8")
    print(f"Synced rules.json (sha256={sha256[:12]}...) -> GeneratedRules.swift & docs/rules.generated.js")


if __name__ == "__main__":
    main()

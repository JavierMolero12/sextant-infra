"""Reads a Terraform plan and rejects security groups that open given ports to given networks.

Only the inline `ingress` of `aws_security_group` is checked (not aws_security_group_rule
or aws_vpc_security_group_ingress_rule resources).
"""
import json
import sys
from pathlib import Path

import yaml

KIND = "deny_security_group_ingress"


def load_rules(directory: Path) -> list[dict]:
    files = sorted([*directory.glob("*.yaml"), *directory.glob("*.yml")])
    rules = []
    for path in files:
        try:
            rule = yaml.safe_load(path.read_text(encoding="utf-8"))
        except yaml.YAMLError as exc:
            raise ValueError(f"{path.name}: YAML no válido ({exc})") from exc
        if isinstance(rule, dict):
            rules.append(rule)
        else:
            print(f"Aviso: {path.name} está vacío o no es un mapa YAML; se ignora", file=sys.stderr)
    return rules


def _as_int(value) -> int | None:
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _opens_port(entry: dict, port: int) -> bool:
    protocol = str(entry.get("protocol")).strip().lower()
    if protocol in ("-1", "all"):
        return True
    low, high = _as_int(entry.get("from_port")), _as_int(entry.get("to_port"))
    return protocol in ("tcp", "6") and low is not None and high is not None and low <= port <= high


def _as_list(value) -> list:
    if value is None:
        return []
    return value if isinstance(value, list) else [value]


def _resources(module: dict):
    yield from module.get("resources") or []
    for child in module.get("child_modules") or []:
        yield from _resources(child)


def violations(plan: dict, rules: list[dict]) -> list[str]:
    found = []
    root = (plan.get("planned_values") or {}).get("root_module") or {}
    for res in _resources(root):
        if res.get("type") != "aws_security_group":
            continue
        for entry in (res.get("values") or {}).get("ingress") or []:
            nets = (entry.get("cidr_blocks") or []) + (entry.get("ipv6_cidr_blocks") or [])
            for rule in rules:
                if rule.get("kind") != KIND:
                    continue  # unknown rule kinds are skipped, not fatal
                cidrs = {str(c) for c in _as_list(rule.get("cidrs"))}
                ports = [p for p in map(_as_int, _as_list(rule.get("ports"))) if p is not None]
                if set(nets) & cidrs and any(_opens_port(entry, p) for p in ports):
                    found.append(
                        f"{res.get('address')}: {rule.get('id', '<sin id>')} - {rule.get('message', '')}"
                    )
    return found


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("Uso: check_guardrails.py <plan.json> <guardrails_dir>")
        return 2
    if not Path(argv[1]).is_dir():
        print(f"Error: {argv[1]} no es un directorio de protecciones")
        return 2
    try:
        plan = json.loads(Path(argv[0]).read_text(encoding="utf-8"))
        rules = load_rules(Path(argv[1]))
    except (OSError, ValueError) as exc:
        print(f"Error leyendo entradas: {exc}")
        return 2
    if not rules:
        print("Protecciones: no hay reglas")
    found = violations(plan, rules)
    for line in found:
        print(f"VIOLACIÓN {line}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

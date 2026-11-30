import json

import yaml

from check_guardrails import load_rules, main, violations

RULE = {
    "id": "no-ssh-from-internet",
    "kind": "deny_security_group_ingress",
    "ports": [22],
    "cidrs": ["0.0.0.0/0", "::/0"],
    "message": "SSH abierto a todo Internet",
}


def ingress(**kw):
    base = {"from_port": 22, "to_port": 22, "protocol": "tcp",
            "cidr_blocks": ["0.0.0.0/0"], "ipv6_cidr_blocks": []}
    return {**base, **kw}


def plan_with(*entries, module="root"):
    sg = {"address": "aws_security_group.web", "type": "aws_security_group",
          "values": {"ingress": list(entries)}}
    if module == "root":
        return {"planned_values": {"root_module": {"resources": [sg]}}}
    return {"planned_values": {"root_module": {
        "resources": [], "child_modules": [{"resources": [sg]}]}}}


def test_ssh_from_world_is_violation():
    found = violations(plan_with(ingress()), [RULE])
    assert len(found) == 1
    assert "aws_security_group.web" in found[0]
    assert "no-ssh-from-internet" in found[0]


def test_port_range_covering_22_is_violation():
    assert len(violations(plan_with(ingress(from_port=0, to_port=65535)), [RULE])) == 1


def test_all_protocols_is_violation():
    entry = ingress(protocol="-1", from_port=0, to_port=0)
    assert len(violations(plan_with(entry), [RULE])) == 1


def test_all_protocol_alias_is_violation():
    entry = ingress(protocol="ALL", from_port=0, to_port=0)
    assert len(violations(plan_with(entry), [RULE])) == 1


def test_protocol_6_and_string_ports_are_tcp():
    entry = ingress(protocol="6", from_port="22", to_port="22")
    assert len(violations(plan_with(entry), [RULE])) == 1
    assert len(violations(plan_with(ingress(protocol="TCP")), [RULE])) == 1


def test_other_protocol_is_fine():
    assert violations(plan_with(ingress(protocol="udp")), [RULE]) == []


def test_ipv6_world_is_violation():
    entry = ingress(cidr_blocks=[], ipv6_cidr_blocks=["::/0"])
    assert len(violations(plan_with(entry), [RULE])) == 1


def test_private_cidr_is_fine():
    assert violations(plan_with(ingress(cidr_blocks=["10.0.0.0/8"])), [RULE]) == []


def test_no_rules_no_violations():
    assert violations(plan_with(ingress()), []) == []


def test_child_module_resources_are_checked():
    assert len(violations(plan_with(ingress(), module="child"), [RULE])) == 1


def test_main_exit_codes(tmp_path, capsys):
    rules = tmp_path / "rules"
    rules.mkdir()
    (rules / "ssh.yaml").write_text(yaml.safe_dump(RULE))
    bad, good = tmp_path / "bad.json", tmp_path / "good.json"
    bad.write_text(json.dumps(plan_with(ingress())))
    good.write_text(json.dumps(plan_with(ingress(cidr_blocks=["10.0.0.0/8"]))))
    assert main([str(bad), str(rules)]) == 1
    assert "no-ssh-from-internet" in capsys.readouterr().out
    assert main([str(good), str(rules)]) == 0


def test_unknown_kind_is_skipped(tmp_path):
    (tmp_path / "x.yml").write_text(yaml.safe_dump({"id": "x", "kind": "future_kind"}))
    rules = load_rules(tmp_path)
    assert violations(plan_with(ingress()), rules) == []


def test_malformed_yaml_returns_2(tmp_path, capsys):
    rules = tmp_path / "rules"
    rules.mkdir()
    (rules / "broken.yaml").write_text("id: [unclosed")
    plan = tmp_path / "plan.json"
    plan.write_text(json.dumps(plan_with(ingress())))
    assert main([str(plan), str(rules)]) == 2
    assert "broken.yaml" in capsys.readouterr().out


def test_scalar_and_string_ports_and_cidrs_are_normalised():
    for variant in ({"ports": ["22"]}, {"ports": 22}, {"ports": "22"},
                    {"cidrs": "0.0.0.0/0"}, {"ports": ["x", 22]}):
        rule = {**RULE, **variant}
        assert len(violations(plan_with(ingress()), [rule])) == 1, variant


def test_non_numeric_ports_match_nothing():
    assert violations(plan_with(ingress()), [{**RULE, "ports": ["ssh"]}]) == []


def test_missing_guardrails_dir_returns_2(tmp_path, capsys):
    plan = tmp_path / "plan.json"
    plan.write_text(json.dumps(plan_with(ingress())))
    assert main([str(plan), str(tmp_path / "nope")]) == 2
    assert "directorio" in capsys.readouterr().out


def test_empty_rules_dir_returns_0(tmp_path, capsys):
    rules = tmp_path / "rules"
    rules.mkdir()
    (rules / "README.md").write_text("no rules yet")
    plan = tmp_path / "plan.json"
    plan.write_text(json.dumps(plan_with(ingress())))
    assert main([str(plan), str(rules)]) == 0
    assert "no hay reglas" in capsys.readouterr().out


def test_rule_without_id_uses_fallback():
    rule = {k: v for k, v in RULE.items() if k != "id"}
    assert "<sin id>" in violations(plan_with(ingress()), [rule])[0]


def test_empty_or_non_mapping_yaml_is_skipped_with_warning(tmp_path, capsys):
    (tmp_path / "empty.yaml").write_text("")
    (tmp_path / "list.yml").write_text("- a\n- b\n")
    assert load_rules(tmp_path) == []
    err = capsys.readouterr().err
    assert "empty.yaml" in err and "list.yml" in err

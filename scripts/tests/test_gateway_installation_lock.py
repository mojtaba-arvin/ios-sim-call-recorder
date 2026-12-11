from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class GatewayInstallationLockTests(unittest.TestCase):
    def test_gateway_locator_and_skill_lock_are_consistent(self) -> None:
        locator = json.loads((ROOT / ".github" / "agent-gateway.json").read_text(encoding="utf-8"))
        lock = json.loads((ROOT / ".github" / "agent-gateway-skill.json").read_text(encoding="utf-8"))
        source = lock["source"]

        self.assertEqual(locator["schema_version"], 1)
        self.assertEqual(locator["gateway_repository"], "mojtaba-arvin/github-agent-gateway")
        self.assertEqual(locator["gateway_repository_id"], 1485549376)
        self.assertEqual(locator["gateway_app_id"], 6081322)
        self.assertEqual(locator["gateway_visibility"], "public")
        self.assertRegex(locator["gateway_ref"], re.compile(r"^[0-9a-f]{40}$"))
        self.assertTrue(locator["gateway_skill_version"])

        self.assertEqual(lock["schema_version"], 1)
        self.assertEqual(lock["document_type"], "gateway_agent_skill_lock")
        self.assertEqual(lock["skill"], "github-agent-gateway")
        self.assertEqual(source["repository_config"], ".github/agent-gateway.json")
        self.assertEqual(source["repository_field"], "gateway_repository")
        self.assertEqual(source["ref_field"], "gateway_ref")
        self.assertEqual(source["ref"], locator["gateway_ref"])
        self.assertEqual(source["path"], "skills/github-agent-gateway/SKILL.md")
        self.assertEqual(source["version_file"], "VERSION")
        self.assertEqual(lock["version"], locator["gateway_skill_version"])

    def test_gateway_capability_document_is_present_and_routed(self) -> None:
        document = (ROOT / ".github" / "agent-capabilities.md").read_text(encoding="utf-8")
        self.assertIn("central Gateway Issue Inbox", document)
        self.assertIn("Public Gateway Inbox", document)
        self.assertIn("gateway-request:v1", document)


if __name__ == "__main__":
    unittest.main()

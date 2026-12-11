from __future__ import annotations
import sys, unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from classify_ci import classify_paths
class ClassifyCITests(unittest.TestCase):
 def test_docs_only(self):
  self.assertEqual(classify_paths(["docs/README.md","README.md"]),{"backend_ci":False,"swift_ci":False,"ios_ci":False,"audio_ci":False,"terraform_ci":False,"policy_ci":False,"docs_ci":True})
 def test_backend_only(self):
  r=classify_paths(["backend/api.py"]); self.assertTrue(r["backend_ci"]); self.assertFalse(any(r[k] for k in ("swift_ci","ios_ci","audio_ci","terraform_ci","policy_ci","docs_ci")))
 def test_swift_core_only(self):
  r=classify_paths(["Packages/CallRecorderCore/Sources/Core.swift"]); self.assertTrue(r["swift_ci"]); self.assertFalse(r["ios_ci"])
 def test_remote_vault_and_app(self):
  self.assertTrue(classify_paths(["Packages/RemoteVaultClient/Sources/Client.swift"])["ios_ci"]); self.assertTrue(classify_paths(["Apps/CallRecorderApp/App.swift"])["ios_ci"])
 def test_terraform_only(self):
  r=classify_paths(["infra/aws/main.tf"]); self.assertTrue(r["terraform_ci"]); self.assertFalse(r["backend_ci"]); self.assertFalse(r["ios_ci"])
 def test_audio_only(self):
  r=classify_paths(["scripts/analyze_call_audio.py"]); self.assertTrue(r["audio_ci"]); self.assertFalse(r["policy_ci"])
 def test_workflow_change_full_matrix(self): self.assertTrue(all(classify_paths([".github/workflows/release-preflight.yml"]).values()))
 def test_policy_change(self):
  r=classify_paths(["scripts/validate_docs.py"]); self.assertTrue(r["policy_ci"]); self.assertFalse(r["ios_ci"])
 def test_unknown_path_fails_safe(self): self.assertTrue(all(classify_paths(["new-root-config.toml"]).values()))
 def test_empty_paths_rejected(self):
  with self.assertRaises(ValueError): classify_paths([])
if __name__=="__main__": unittest.main()

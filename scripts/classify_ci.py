#!/usr/bin/env python3
"""Classify pull-request paths into the smallest safe CI test set."""
from __future__ import annotations
import argparse, json, os, urllib.request
from pathlib import PurePosixPath
CHECKS=("backend_ci","swift_ci","ios_ci","audio_ci","terraform_ci","policy_ci","docs_ci")
def classify_paths(paths: list[str]) -> dict[str,bool]:
    if not paths: raise ValueError("changed path list is empty; refusing to skip CI")
    result={key:False for key in CHECKS}
    for raw in paths:
        path=raw.lstrip("./")
        if not path or path.startswith("/") or ".." in PurePosixPath(path).parts: return {k:True for k in CHECKS}
        if path.startswith(".github/workflows/"): return {k:True for k in CHECKS}
        if path.startswith("backend/") or path in {"compose.staging.yml",".dockerignore"}: result["backend_ci"]=True
        elif path.startswith("Packages/CallRecorderCore/"): result["swift_ci"]=True
        elif path.startswith(("Packages/RemoteVaultClient/","Apps/","CallRecorder.xcodeproj/")) or path=="project.yml": result["ios_ci"]=True
        elif path in {"scripts/analyze_call_audio.py","scripts/tests/test_analyze_call_audio.py"}: result["audio_ci"]=True
        elif path.startswith("infra/aws/"): result["terraform_ci"]=True
        elif path.startswith((".github/",".agents/","policies/","scripts/")) or path in {"AGENTS.md","bootstrap-manifest.json","COMMIT_IDENTITY.md"}: result["policy_ci"]=True
        elif path.startswith("docs/") or path in {"README.md","CHANGELOG.md","CONTRIBUTING.md","DECISIONS.md","LICENSE"}: result["docs_ci"]=True
        else: return {k:True for k in CHECKS}
    return result
def changed_paths(repository: str, pull_request: str, token: str) -> list[str]:
    paths=[]; page=1
    while True:
        url=f"https://api.github.com/repos/{repository}/pulls/{pull_request}/files?per_page=100&page={page}"
        req=urllib.request.Request(url,headers={"Accept":"application/vnd.github+json","Authorization":"Bearer "+token,"X-GitHub-Api-Version":"2022-11-28"})
        with urllib.request.urlopen(req,timeout=20) as response: batch=json.load(response)
        paths.extend(item["filename"] for item in batch)
        if len(batch)<100: return paths
        page+=1
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--event",required=True); parser.add_argument("--repository",required=True); parser.add_argument("--pull-request",default="")
    args=parser.parse_args()
    if args.event=="pull_request":
        token=os.environ.get("GH_TOKEN","")
        if not args.pull_request or not token: raise SystemExit("PR number and GH_TOKEN are required for safe path classification")
        checks=classify_paths(changed_paths(args.repository,args.pull_request,token))
    else: checks={k:True for k in CHECKS}
    lines=[f"{k}={'true' if v else 'false'}" for k,v in checks.items()]
    output=os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output,"a",encoding="utf-8") as handle: handle.write("\n".join(lines)+"\n")
    print("\n".join(lines))
if __name__=="__main__": main()

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class StagingDeploymentContractTests(unittest.TestCase):
    def test_deploy_workflow_resolves_and_uses_the_commit_image_digest(self) -> None:
        workflow = (ROOT / ".github" / "workflows" / "deploy-staging.yml").read_text(
            encoding="utf-8"
        )
        self.assertIn('imageTag="$GITHUB_SHA"', workflow)
        self.assertIn('IMAGE_URI="$ECR_REPOSITORY@$IMAGE_DIGEST"', workflow)
        self.assertIn("aws ecs register-task-definition", workflow)
        self.assertIn('map(.image = $image)', workflow)
        terraform = (ROOT / "infra" / "aws" / "main.tf").read_text(encoding="utf-8")
        self.assertIn('"ecr:DescribeImages"', terraform)

    def test_migrations_use_the_new_api_task_definition(self) -> None:
        workflow = (ROOT / ".github" / "workflows" / "deploy-staging.yml").read_text(
            encoding="utf-8"
        )
        self.assertIn('API_TASK_DEFINITION: ${{ steps.task-definitions.outputs.api_task_definition }}', workflow)
        self.assertIn('--task-definition "$API_TASK_DEFINITION"', workflow)
        self.assertIn('"command":["python","migrate.py"]', workflow)

    def test_all_ecs_services_are_updated_to_the_registered_revision(self) -> None:
        workflow = (ROOT / ".github" / "workflows" / "deploy-staging.yml").read_text(
            encoding="utf-8"
        )
        for variable in (
            "API_TASK_DEFINITION",
            "WORKER_TASK_DEFINITION",
            "RETENTION_TASK_DEFINITION",
        ):
            self.assertIn(variable, workflow)
        self.assertIn('--task-definition "$WORKER_TASK_DEFINITION"', workflow)
        self.assertIn('--task-definition "$RETENTION_TASK_DEFINITION"', workflow)

    def test_terraform_does_not_revert_deployed_task_definition_revisions(self) -> None:
        terraform = (ROOT / "infra" / "aws" / "main.tf").read_text(encoding="utf-8")
        self.assertEqual(terraform.count("ignore_changes = [task_definition]"), 3)

    def test_documentation_explains_deployment_ownership_and_digest_pinning(self) -> None:
        readme = (ROOT / "infra" / "aws" / "README.md").read_text(encoding="utf-8")
        self.assertIn("exact ECR content digest", readme)
        self.assertIn("ignore Terraform changes to", readme)


if __name__ == "__main__":
    unittest.main()

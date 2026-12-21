import unittest

from scripts.ios.sanitize_ghif_product_e2e_log import sanitize_text


class GhifProductE2ELogSanitizerTests(unittest.TestCase):
    def test_redacts_exact_fixture_values_and_bearer_tokens(self):
        fixture = {
            "phone": "+12025550127",
            "otp": "381624",
            "challenge_id": "c0a80123-4567-489a-9abc-1234567890ab",
        }
        raw = (
            "phone=+12025550127 otp=381624 "
            "challenge_id=c0a80123-4567-489a-9abc-1234567890ab "
            "Authorization: Bearer eyJhbGciOiJub25lIn0.eyJzdWIiOiIxMjM0NTYifQ.signaturevalue"
        )

        sanitized = sanitize_text(raw, fixture)

        for value in fixture.values():
            self.assertNotIn(value, sanitized)
        self.assertIn("[REDACTED]", sanitized)
        self.assertIn("Authorization:", sanitized)

    def test_redacts_structured_secret_fields_without_fixture(self):
        raw = (
            '{"phone":"+12025550127","otp":"381624",'
            '"challenge_id":"c0a80123-4567-489a-9abc-1234567890ab",'
            '"access_token":"secret-access-token"}'
        )

        sanitized = sanitize_text(raw)

        self.assertNotIn("+12025550127", sanitized)
        self.assertNotIn("381624", sanitized)
        self.assertNotIn("c0a80123-4567-489a-9abc-1234567890ab", sanitized)
        self.assertNotIn("secret-access-token", sanitized)
        self.assertIn("[REDACTED]", sanitized)

    def test_redacts_database_dsn_and_environment_passwords(self):
        raw = "DATABASE_URL=postgres://ghif:private-db-pass@localhost:5432/ghif password=another-secret"
        sanitized = sanitize_text(raw)
        self.assertNotIn("private-db-pass", sanitized)
        self.assertNotIn("another-secret", sanitized)
        self.assertIn("postgres://ghif:[REDACTED]@localhost", sanitized)


    def test_redacts_prefixed_environment_secret_names(self):
        raw = (
            "AWS_ACCESS_KEY_ID=fake-aws-access "
            "AWS_SECRET_ACCESS_KEY=fake-aws-secret "
            "MINIO_ROOT_PASSWORD=\"fake minio password\" "
            "S3_ACCESS_KEY=fake-s3-access "
            "S3_SECRET_KEY=fake-s3-secret "
            "GITHUB_TOKEN=fake-github-token "
            "DATABASE_PASSWORD=\"fake database password\""
        )

        sanitized = sanitize_text(raw)

        for value in (
            "fake-aws-access",
            "fake-aws-secret",
            "fake minio password",
            "fake-s3-access",
            "fake-s3-secret",
            "fake-github-token",
            "fake database password",
        ):
            self.assertNotIn(value, sanitized)
        self.assertIn("[REDACTED]", sanitized)

    def test_redacts_runner_specific_paths_without_losing_service_context(self):
        raw = (
            "DockerRootDir=/Users/runner/Library/Containers/com.docker.docker/Data "
            "temp=/private/var/folders/ab/cdef/T/session "
            "cache=/var/folders/xy/1234/C "
            "mount=/Volumes/RunnerDisk/work "
            "service=ghif-api"
        )

        sanitized = sanitize_text(raw)

        self.assertNotIn("/Users/runner", sanitized)
        self.assertNotIn("/private/var/folders/ab", sanitized)
        self.assertNotIn("/var/folders/xy", sanitized)
        self.assertNotIn("/Volumes/RunnerDisk", sanitized)
        self.assertIn("/Users/[REDACTED]", sanitized)
        self.assertIn("/private/var/folders/[REDACTED]", sanitized)
        self.assertIn("/var/folders/[REDACTED]", sanitized)
        self.assertIn("/Volumes/[REDACTED]", sanitized)
        self.assertIn("service=ghif-api", sanitized)


if __name__ == "__main__":
    unittest.main()

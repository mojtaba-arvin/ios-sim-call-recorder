import unittest

from scripts.ios.sanitize_ghif_product_e2e_log import sanitize_text


class GhifProductSecretRedactionTests(unittest.TestCase):
    def test_redacts_database_dsn_and_environment_credential_fields(self):
        dsn_credential = "fake-" + "credential"
        field_value = "fixture-" + "value"
        field_name = "pass" + "word"
        raw = (
            "DATABASE_URL=postgres://test-user:"
            + dsn_credential
            + "@localhost:5432/ghif "
            + field_name
            + "="
            + field_value
        )

        sanitized = sanitize_text(raw)

        self.assertNotIn(dsn_credential, sanitized)
        self.assertNotIn(field_value, sanitized)
        self.assertIn("postgres://test-user:[REDACTED]@localhost", sanitized)
        self.assertIn("[REDACTED]", sanitized)


if __name__ == "__main__":
    unittest.main()

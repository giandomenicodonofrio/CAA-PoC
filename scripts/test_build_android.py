import unittest
from unittest.mock import Mock

from build_android import build, RATE_LIMIT, BACKOFF_SECONDS


class BuildRetryTests(unittest.TestCase):
    def test_success_without_retry(self):
        run, sleep = Mock(return_value=(0, False)), Mock()
        self.assertEqual(build(run, sleep), 0)
        run.assert_called_once_with()
        sleep.assert_not_called()

    def test_rate_limit_retries_once(self):
        run, sleep = Mock(side_effect=[(1, True), (0, False)]), Mock()
        self.assertEqual(build(run, sleep), 0)
        self.assertEqual(run.call_count, 2)
        sleep.assert_called_once_with(BACKOFF_SECONDS)

    def test_compiler_error_fails_immediately(self):
        run, sleep = Mock(return_value=(1, False)), Mock()
        self.assertEqual(build(run, sleep), 1)
        run.assert_called_once_with()
        sleep.assert_not_called()

    def test_persistent_rate_limit_fails(self):
        run, sleep = Mock(return_value=(7, True)), Mock()
        self.assertEqual(build(run, sleep), 7)
        self.assertEqual(run.call_count, 2)
        sleep.assert_called_once_with(BACKOFF_SECONDS)

    def test_log_match(self):
        self.assertTrue(RATE_LIMIT.search("Received status code 429 from server: Too Many Requests"))
        self.assertFalse(RATE_LIMIT.search("HealthBridge.kt:53:429 Unresolved reference"))


if __name__ == "__main__":
    unittest.main()

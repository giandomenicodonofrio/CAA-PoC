import unittest

from android_toolchain import patch_settings, patch_wrapper, patch_app


class ToolchainTests(unittest.TestCase):
    def test_flutter_kotlin_dsl(self):
        original = '''plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.1.0" apply false
}'''
        result = patch_settings(original)
        self.assertIn('version "8.10.1"', result)
        self.assertIn('version "2.2.20"', result)
        self.assertEqual(patch_settings(result), result)
        app = """android {
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
}"""
        result = patch_app(app, True)
        self.assertIn("compileSdk = 36", result)
        self.assertIn('ndkVersion = "27.0.12077973"', result)
        self.assertEqual(patch_app(result, True), result)

    def test_wrapper(self):
        result = patch_wrapper("distributionUrl=https\\://services.gradle.org/distributions/gradle-8.12-all.zip")
        self.assertIn("gradle-8.11.1-bin.zip", result)
        self.assertEqual(patch_wrapper(result), result)

    def test_fail_closed(self):
        with self.assertRaises(ValueError):
            patch_app("android {}", True)


if __name__ == "__main__":
    unittest.main()

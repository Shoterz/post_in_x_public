from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
RUNTIME_FILES = [
    ROOT / "login.py",
    ROOT / "post_caption.py",
    ROOT / "app" / "quick_install_dev.sh",
]


class PublicReleaseTests(unittest.TestCase):
    def test_public_readme_and_metadata_are_release_ready(self):
        readme_path = ROOT / "README.md"
        license_path = ROOT / "LICENSE"
        gitignore_path = ROOT / ".gitignore"
        image_path = ROOT / "assets" / "post-in-x-demo.png"

        self.assertTrue(readme_path.exists(), "README.md must exist")
        self.assertTrue(license_path.exists(), "LICENSE must exist")
        self.assertTrue(gitignore_path.exists(), ".gitignore must exist")
        self.assertTrue(image_path.exists(), "demo image must exist")

        readme = readme_path.read_text()
        for required in (
            "![Post in X macOS app](assets/post-in-x-demo.png)",
            "git clone https://github.com/Shoterz/post_in_x_public.git",
            "bash setup.sh",
            "codex login status",
            "Post to X",
            "--dry-run",
        ):
            self.assertIn(required, readme)

        for stale in ("Build" + "InX", "mlx-whisper", "transcribe", "DMG"):
            self.assertNotIn(stale, readme)

        license_text = license_path.read_text()
        self.assertIn("Copyright (c) 2026 Shoterz", license_text)

        gitignore = gitignore_path.read_text()
        for ignored in (".env", "venv/", "app/.swiftpm/", "voice/examples_master.jsonl"):
            self.assertIn(ignored, gitignore)

    def test_setup_files_cover_first_run(self):
        setup_path = ROOT / "setup.sh"
        requirements_path = ROOT / "requirements.txt"
        self.assertTrue(setup_path.exists(), "setup.sh must exist")
        self.assertTrue(requirements_path.exists(), "requirements.txt must exist")

        setup = setup_path.read_text()
        for required in (
            "uname -s",
            "uname -m",
            "xcode-select -p",
            "python3 -m venv venv",
            "pip install -r requirements.txt",
            "playwright install chromium",
            "python -m unittest discover -s tests -v",
            "swift build --package-path app -c release",
            "codex login",
            "login.py",
            "quick_install_dev.sh",
        ):
            self.assertIn(required, setup)

        self.assertEqual("playwright>=1.50,<2", requirements_path.read_text().strip())

    def test_runtime_files_have_no_private_identifiers(self):
        combined = "\n".join(path.read_text() for path in RUNTIME_FILES)
        for forbidden in (
            "Build" + "InX",
            "/" + "Users/",
            "Downloads/" + "post_in_x",
        ):
            self.assertNotIn(forbidden, combined)
        self.assertIn("com.shoterz.postinx", combined)

    def test_login_and_poster_use_postinx_profile(self):
        login = (ROOT / "login.py").read_text()
        poster = (ROOT / "post_caption.py").read_text()
        profile_tail = '/"PostInX"/"browser-profile"'
        self.assertIn(profile_tail, "".join(login.split()))
        self.assertIn(profile_tail, "".join(poster.split()))


if __name__ == "__main__":
    unittest.main()

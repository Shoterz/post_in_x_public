import json
import os
import unittest
from unittest import mock

import gen_captions


class EnvMixin:
    def setUp(self):
        self.env_patch = mock.patch.dict(os.environ, {}, clear=True)
        self.env_patch.start()

    def tearDown(self):
        self.env_patch.stop()


class ProviderTests(EnvMixin, unittest.TestCase):
    def test_codex_command_uses_exec_and_schema(self):
        completed = subprocess_result(
            returncode=0,
            stdout=json.dumps({"captions": ["one", "two", "three"]}),
            stderr="",
        )

        with mock.patch.object(gen_captions, "_find_executable", return_value="/usr/local/bin/codex"), \
             mock.patch.object(gen_captions, "_codex_login_ok", return_value=True), \
             mock.patch.object(gen_captions.subprocess, "run", return_value=completed) as run_mock:
            result = gen_captions._run_codex_provider(
                "system",
                "user",
                gen_captions.build_schema(3),
                "fast",
            )

        self.assertTrue(result["success"])
        cmd = run_mock.call_args.kwargs.get("args") or run_mock.call_args.args[0]
        self.assertEqual(cmd[:4], ["/usr/local/bin/codex", "--ask-for-approval", "never", "exec"])
        self.assertIn("--output-schema", cmd)
        self.assertIn("--ephemeral", cmd)
        self.assertIn("--sandbox", cmd)
        self.assertIn("read-only", cmd)
        self.assertIn("-m", cmd)
        self.assertIn("gpt-5.4-mini", cmd)
        self.assertEqual(run_mock.call_args.kwargs["input"].count("SYSTEM INSTRUCTIONS"), 1)

    def test_codex_json_parse_result(self):
        completed = subprocess_result(
            returncode=0,
            stdout='{"detected_type":"workflow","captions":["a","b","c"]}',
            stderr="",
        )
        with mock.patch.object(gen_captions, "_find_executable", return_value="/usr/local/bin/codex"), \
             mock.patch.object(gen_captions, "_codex_login_ok", return_value=True), \
             mock.patch.object(gen_captions.subprocess, "run", return_value=completed):
            provider = gen_captions._run_codex_provider("system", "user", gen_captions.build_schema(3, auto=True), "smart")

        result = gen_captions._finalize_structured_output(
            provider["structured"],
            type_name="auto",
            count=3,
            auto_mode=True,
            thread_mode=False,
            provider=provider["provider"],
            model=provider["model"],
            duration_ms=provider["duration_ms"],
        )
        self.assertTrue(result["success"])
        self.assertEqual(result["detected_type"], "workflow")
        self.assertEqual(result["captions"], ["a", "b", "c"])

    def test_auto_provider_selection_prefers_openai_after_codex_unavailable(self):
        os.environ["POST_IN_X_PROVIDER"] = "auto"
        os.environ["POST_IN_X_API_KEY"] = "key"
        with mock.patch.object(gen_captions, "_codex_available", return_value=False):
            self.assertEqual(gen_captions._provider_attempts("auto"), ["openai"])

    def test_openai_fallback_parses_chat_completion(self):
        os.environ["POST_IN_X_PROVIDER"] = "openai"
        os.environ["POST_IN_X_API_KEY"] = "key"
        api_response = {
            "choices": [
                {"message": {"content": json.dumps({"captions": ["a", "b", "c"]})}}
            ]
        }
        with mock.patch.object(gen_captions, "_post_json", return_value=api_response) as post_mock:
            result = gen_captions._run_openai_provider("system", "user", gen_captions.build_schema(3), "fast")

        self.assertTrue(result["success"])
        self.assertEqual(result["structured"]["captions"], ["a", "b", "c"])
        payload = post_mock.call_args.args[2]
        self.assertEqual(payload["response_format"], {"type": "json_object"})

    def test_schema_violation_for_wrong_caption_count(self):
        result = gen_captions._finalize_structured_output(
            {"captions": ["only one"]},
            type_name="workflow",
            count=3,
            auto_mode=False,
            thread_mode=False,
            provider="codex",
            model="gpt-5.4-mini",
            duration_ms=10,
        )
        self.assertFalse(result["success"])
        self.assertEqual(result["error"], "schema_violation")

    def test_missing_provider_auth(self):
        os.environ["POST_IN_X_PROVIDER"] = "auto"
        with mock.patch.object(gen_captions, "_codex_available", return_value=False):
            result = gen_captions._run_provider("system", "user", gen_captions.build_schema(3), "fast")

        self.assertFalse(result["success"])
        self.assertEqual(result["error"], "provider_not_configured")


def subprocess_result(returncode, stdout, stderr):
    return gen_captions.subprocess.CompletedProcess(
        args=["codex"],
        returncode=returncode,
        stdout=stdout,
        stderr=stderr,
    )


if __name__ == "__main__":
    unittest.main()

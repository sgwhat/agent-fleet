import json
import re
import unittest
from pathlib import Path


TUI_DIR = Path(__file__).resolve().parents[1]


class DashboardConfigTest(unittest.TestCase):
    def test_dashboard_mark_is_short_single_word(self):
        index = (TUI_DIR / "Dashboard" / "index.html").read_text()
        match = re.search(r'<div class="mark">([^<]+)</div>', index)

        self.assertIsNotNone(match)
        self.assertEqual(match.group(1), "syslab")
        self.assertRegex(match.group(1), r"^[A-Za-z]+$")

    def test_dashboard_uses_external_status_config(self):
        index = (TUI_DIR / "Dashboard" / "index.html").read_text()

        self.assertIn("/dashboard-config.json", index)
        self.assertNotIn("cpu-nat", index)
        self.assertNotIn("/status/host-1.json", index)
        self.assertIsNone(re.search(r"const\s+sources\s*=\s*\[", index))

    def test_example_config_and_deploy_paths_are_wired(self):
        config_path = TUI_DIR / "Dashboard" / "dashboard-config.example.json"
        config = json.loads(config_path.read_text())

        self.assertEqual(
            config,
            {"statusSources": [{"name": "host-1", "url": "/status/host-1.json"}]},
        )

        deploy_gateway = (TUI_DIR / "deploy" / "deploy-gateway.sh").read_text()
        self.assertIn("DASHBOARD_CONFIG", deploy_gateway)
        self.assertIn("dashboard-config.json", deploy_gateway)

        nginx_conf = (TUI_DIR / "Nginx" / "config" / "nginx.conf").read_text()
        self.assertIn("location = /dashboard-config.json", nginx_conf)

    def test_deploy_scripts_do_not_read_repo_config_files(self):
        for script in ("deploy-gateway.sh", "deploy-agent.sh"):
            with self.subTest(script=script):
                text = (TUI_DIR / "deploy" / script).read_text()
                self.assertNotIn("config.env", text)
                self.assertNotIn("config.local.env", text)


if __name__ == "__main__":
    unittest.main()

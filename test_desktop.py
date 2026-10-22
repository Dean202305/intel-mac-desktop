#!/usr/bin/python3
"""End-to-end MCP verification against our dedicated fixture, never user documents."""
import base64
import json
from pathlib import Path
import subprocess
import time
import unittest

ROOT = Path(__file__).resolve().parent
FIXTURE = "io.github.Dean202305.intel-mac-desktop"

class MCPDesktopTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.proc = subprocess.Popen(["/usr/bin/python3", str(ROOT / "server.py")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        cls.seq = 0

    @classmethod
    def tearDownClass(cls):
        cls.proc.stdin.close()
        cls.proc.wait(timeout=5)
        cls.proc.stdout.close()

    def rpc(self, method, params=None):
        type(self).seq += 1
        request = {"jsonrpc": "2.0", "id": self.seq, "method": method, "params": params or {}}
        self.proc.stdin.write(json.dumps(request) + "\n")
        self.proc.stdin.flush()
        response = json.loads(self.proc.stdout.readline())
        self.assertEqual(response["id"], self.seq)
        self.assertNotIn("error", response)
        return response["result"]

    def tool(self, name, args=None):
        result = self.rpc("tools/call", {"name": name, "arguments": args or {}})
        self.assertFalse(result.get("isError"), result)
        return json.loads(result["content"][0]["text"])

    def nodes(self, node):
        yield node
        for child in node.get("children", []):
            yield from self.nodes(child)

    def test_01_protocol(self):
        init = self.rpc("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "integration-test", "version": "1"}})
        self.assertEqual(init["serverInfo"]["name"], "intel-mac-desktop")
        tools = self.rpc("tools/list")["tools"]
        self.assertEqual(len(tools), 10)
        self.assertEqual(self.rpc("ping"), {})
        denied = self.rpc("tools/call", {"name": "desktop_click", "arguments": {"bundleId": FIXTURE, "x": True, "y": 1}})
        self.assertTrue(denied["isError"])

    def test_02_capture(self):
        permissions = self.tool("desktop_permissions")
        self.assertTrue(permissions["accessibility"])
        self.assertTrue(permissions["screenRecording"])
        self.assertFalse(permissions["locked"])
        result = self.rpc("tools/call", {"name": "desktop_screenshot", "arguments": {"maxWidth": 1280}})
        self.assertFalse(result["isError"], result)
        metadata = json.loads(result["content"][0]["text"])
        image = base64.b64decode(result["content"][1]["data"], validate=True)
        self.assertEqual(image[:8], b"\x89PNG\r\n\x1a\n")
        self.assertLessEqual(metadata["width"], 1280)
        self.assertGreater(metadata["height"], 0)
        self.assertAlmostEqual(metadata["width"] * metadata["pointsPerImagePixelX"], metadata["displayBounds"]["width"])

    def test_03_input_and_stop(self):
        stop_file = Path.home() / ".codex/intel-mac-desktop/STOP"
        self.assertFalse(stop_file.exists(), "Remove STOP file explicitly before running input test")
        nodes = list(self.nodes(self.tool("desktop_tree", {"bundleId": FIXTURE, "depth": 6})["tree"]))
        field = next(n for n in nodes if n.get("AXIdentifier") == "verification-text")
        button = next(n for n in nodes if n.get("AXIdentifier") == "verification-button")
        original_count = next(n["AXValue"] for n in nodes if str(n.get("AXValue", "")).startswith("Clicks: "))
        for element in [button, field]:
            p, s = element["position"], element["size"]
            self.tool("desktop_click", {"bundleId": FIXTURE, "x": p["x"] + s["width"] / 2, "y": p["y"] + s["height"] / 2})
            time.sleep(0.2)
        self.tool("desktop_type", {"bundleId": FIXTURE, "text": "replace-this-sentinel"})
        time.sleep(0.1)
        self.tool("desktop_key", {"bundleId": FIXTURE, "key": "a", "modifiers": ["command"]})
        message = "Intel 中文输入 ✓ 😀"
        self.tool("desktop_type", {"bundleId": FIXTURE, "text": message})
        time.sleep(0.3)
        nodes = list(self.nodes(self.tool("desktop_tree", {"bundleId": FIXTURE, "depth": 6})["tree"]))
        self.assertEqual(next(n["AXValue"] for n in nodes if n.get("AXIdentifier") == "verification-text"), message)
        self.assertIn("Clicks: " + str(int(original_count.split(": ")[1]) + 1), [n.get("AXValue") for n in nodes])
        try:
            self.tool("desktop_stop", {"stopped": True})
            blocked = self.rpc("tools/call", {"name": "desktop_type", "arguments": {"bundleId": FIXTURE, "text": "must not appear"}})
            self.assertTrue(blocked["isError"])
            nodes = list(self.nodes(self.tool("desktop_tree", {"bundleId": FIXTURE, "depth": 6})["tree"]))
            self.assertEqual(next(n["AXValue"] for n in nodes if n.get("AXIdentifier") == "verification-text"), message)
        finally:
            self.tool("desktop_stop", {"stopped": False})

if __name__ == "__main__":
    unittest.main(verbosity=2)

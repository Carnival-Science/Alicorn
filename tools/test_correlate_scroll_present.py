import unittest
from correlate_scroll_present import correlate, perfetto_trace


class CorrelationTests(unittest.TestCase):
    def test_only_isolated_unique_displayed_wheel_frames_match(self):
        line = ("[alicorn-input-batch] first=1 last=1 count=1 kind=1027 submission=7 revision=8 "
                "input_qpc=1000 present_start_qpc=2000 present_end_qpc=2100 qpc_frequency=1000")
        row = {"ProcessID": "42", "CPUStartQPCTimeInMs": "2000", "MsCPUBusy": "50", "MsUntilDisplayed": "12",
               "PresentMode": "Composed: Flip", "SyncInterval": "1"}
        result = correlate([line], [row], 42)
        self.assertEqual(result["matches"][0]["latency_ms"], 1062)
        self.assertEqual(result["matches"][0]["present_call_ms"], 100)
        self.assertFalse(correlate([line], [row, row], 42)["matches"])
        self.assertFalse(correlate([line.replace("count=1", "count=2")], [row], 42)["matches"])
        self.assertFalse(correlate([line], [dict(row, MsUntilDisplayed="NA")], 42)["matches"])
        self.assertFalse(correlate([line], [row], 43)["matches"])
        self.assertFalse(correlate([line.replace("input_qpc=1000", "input_qpc=0")], [row], 42)["matches"])
        self.assertFalse(correlate([line.replace("kind=1027", "kind=1024")], [row], 42)["matches"])
        trace = perfetto_trace(result["matches"])["traceEvents"]
        self.assertEqual(trace[0]["dur"], 1062000)
        self.assertEqual(trace[1]["ts"], 1050000)


if __name__ == "__main__":
    unittest.main()

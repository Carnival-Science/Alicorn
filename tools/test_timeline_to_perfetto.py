import unittest

from timeline_to_perfetto import convert, convert_aligned


class TimelineConversionTests(unittest.TestCase):
    def test_order_clock_and_redaction(self):
        trace = convert({
            "schema": 1,
            "kind": "alicorn-flight-recorder",
            "timestamp_clock": "monotonic",
            "samples": [{"timestamp_ns": 3000, "activity_class": "app", "cause": {"id": 9},
                         "work": {"layout_visits": 2}, "timing_ns": {"application_build": 10}}],
            "pointer_events": [{"timestamp_ns": 1000, "kind": "down", "sequence": 2,
                                "cause_id": 9, "target": {"id": 7}, "window_point": {"x": 42}}],
        })
        self.assertEqual([event["ts"] for event in trace["traceEvents"]], [1, 3])
        self.assertEqual(trace["traceEvents"][0]["args"]["cause_id"], 9)
        self.assertNotIn("window_point", trace["traceEvents"][0]["args"])
        self.assertTrue(all(event["ph"] == "i" for event in trace["traceEvents"]))

    def test_aligns_qpc_and_rejects_missing_clock(self):
        timeline = {"schema": 1, "kind": "alicorn-flight-recorder", "timestamp_clock": "monotonic",
                    "clock_calibration": {"domain": "windows_qpc", "host_ns": 1000000,
                                          "counter": 2000, "frequency": 1000000, "uncertainty_ns": 4},
                    "samples": [{"timestamp_ns": 1000000, "activity_class": "app", "cause": {},
                                 "work": {}, "timing_ns": {}}], "pointer_events": []}
        scroll = {"matches": [{"input": 1, "submission": 2, "revision": 3, "present_call_ms": 0.1,
                               "input_qpc_ms": "2.5", "present_qpc_ms": "3", "display_qpc_ms": "4"}]}
        trace = convert_aligned(timeline, scroll)
        self.assertEqual([e["ts"] for e in trace["traceEvents"]], [0, 500, 1000])
        self.assertEqual(trace["otherData"]["calibration_uncertainty_ns"], 4)
        with self.assertRaises(ValueError):
            convert_aligned(dict(timeline, clock_calibration={}), scroll)

    def test_rejects_unknown_schema(self):
        with self.assertRaises(ValueError):
            convert({"schema": 2, "kind": "alicorn-flight-recorder"})


if __name__ == "__main__":
    unittest.main()

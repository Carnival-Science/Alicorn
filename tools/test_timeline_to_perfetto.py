import unittest

from timeline_to_perfetto import convert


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

    def test_rejects_unknown_schema(self):
        with self.assertRaises(ValueError):
            convert({"schema": 2, "kind": "alicorn-flight-recorder"})


if __name__ == "__main__":
    unittest.main()

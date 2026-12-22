import unittest

from compare_diagnostic_timelines import compare, summarize


def capture(values):
    return {"schema": 1, "kind": "alicorn-flight-recorder", "timestamp_clock": "monotonic",
            "samples": [{"activity_class": "app", "work": {"layout_visits": value,
                         "global_work_by_reason": {"fallback": 1}},
                         "timing_ns": {"application_build": value}} for value in values]}


class ComparisonTests(unittest.TestCase):
    def test_totals_and_percentiles(self):
        result = compare(capture([1, 2, 3]), capture([5]))
        self.assertEqual(result["before"]["timing_ns"]["application_build"]["p50"], 2)
        self.assertEqual(result["work_delta"]["layout_visits"], -1)
        self.assertEqual(result["work_delta"]["global_work_by_reason.fallback"], -2)
        self.assertEqual(summarize(capture([]))["timing_ns"], {})

    def test_unknown_schema_rejected(self):
        with self.assertRaises(ValueError):
            summarize({"schema": 2})

    def test_live_bytes_are_a_gauge(self):
        timeline = capture([1, 2, 3])
        for sample, value in zip(timeline["samples"], [10, 30, 20]):
            sample["work"]["persistent_bytes_live"] = value
        result = summarize(timeline)
        self.assertEqual(result["gauges"]["persistent_bytes_live"], {"last": 20, "peak": 30})
        self.assertNotIn("persistent_bytes_live", result["work_totals"])


if __name__ == "__main__":
    unittest.main()

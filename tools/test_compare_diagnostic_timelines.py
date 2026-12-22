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


if __name__ == "__main__":
    unittest.main()

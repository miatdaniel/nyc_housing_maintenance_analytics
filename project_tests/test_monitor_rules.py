"""Check budget boundaries without starting Spark or sending notifications."""

import ast
import json
import unittest
from decimal import Decimal, InvalidOperation
from datetime import datetime, timedelta, timezone
from pathlib import Path


SOURCE = Path(__file__).resolve().parents[1] / "notebooks" / "notebook_housing_monitor.py"
TREE = ast.parse(SOURCE.read_text(encoding="utf-8"), filename=str(SOURCE))
FUNCTIONS = [
    node for node in TREE.body
    if isinstance(node, ast.FunctionDef) and node.name in {"budget_demo_values", "billing_payload", "cost_values", "health_outcome"}
]
NAMESPACE = {"Decimal": Decimal, "InvalidOperation": InvalidOperation, "json": json, "timedelta": timedelta}
exec(compile(ast.Module(body=FUNCTIONS, type_ignores=[]), str(SOURCE), "exec"), NAMESPACE)
budget_demo_values = NAMESPACE["budget_demo_values"]
billing_payload = NAMESPACE["billing_payload"]
cost_values = NAMESPACE["cost_values"]
health_outcome = NAMESPACE["health_outcome"]


class BudgetRuleTests(unittest.TestCase):
    def test_actual_spend_boundary(self):
        for spend, expected in (("84.99", False), ("85.00", True), ("85.01", True)):
            with self.subTest(spend=spend):
                self.assertIs(budget_demo_values("100", spend)["alert_condition"], expected)

    def test_forecast_boundary_with_low_actual_spend(self):
        for forecast, expected in (("84.99", False), ("85.00", True), ("85.01", True)):
            with self.subTest(forecast=forecast):
                self.assertIs(budget_demo_values("100", "10", forecast)["alert_condition"], expected)

    def test_missing_forecast_does_not_trigger_or_become_zero(self):
        for missing in ("", " ", None):
            with self.subTest(missing=missing):
                values = budget_demo_values("100", "84.99", missing)
                self.assertIsNone(values["forecast"])
                self.assertIsNone(values["forecast_percent"])
                self.assertFalse(values["alert_condition"])

    def test_invalid_amounts_fail_before_storage(self):
        cases = (
            ("0", "0", ""),
            ("NaN", "0", ""),
            ("Infinity", "0", ""),
            ("100", "-1", ""),
            ("100", "0", "-1"),
            ("100", "0", "not an amount"),
            ("100", "84.999", ""),
            ("100", "0", "85.001"),
            ("10000000000000000", "0", ""),
        )
        for budget, spend, forecast in cases:
            with self.subTest(budget=budget, spend=spend, forecast=forecast):
                with self.assertRaises(ValueError):
                    budget_demo_values(budget, spend, forecast)


class BillingResponseTests(unittest.TestCase):
    def test_named_columns_preserve_currency_and_credits(self):
        payload = {"properties": {
            "columns": [{"name": "Currency"}, {"name": "UsageDate"}, {"name": "Cost"}],
            "rows": [["USD", 20261216, 2.5], ["USD", 20261217, -0.1]],
        }}
        amount, currency = cost_values(billing_payload(json.dumps(payload), "query"))
        self.assertEqual(amount, Decimal("2.4"))
        self.assertEqual(currency, "USD")

    def test_unavailable_forecast_is_not_zero(self):
        self.assertIsNone(billing_payload("null", "forecast"))
        self.assertIsNone(billing_payload('{"statusCode":204}', "forecast"))
        with self.assertRaises(ValueError):
            billing_payload("null", "query")

    def test_missing_and_invalid_responses_fail_explicitly(self):
        for response in ("", "{broken", '{"error":"Unauthorized"}'):
            with self.subTest(response=response):
                with self.assertRaises(ValueError):
                    billing_payload(response, "query")
        for rows in ([], [[1, "USD"], [2, "EUR"]]):
            with self.subTest(rows=rows):
                with self.assertRaises(ValueError):
                    cost_values({"properties": {
                        "columns": [{"name": "Cost"}, {"name": "Currency"}], "rows": rows,
                    }})


class HealthRuleTests(unittest.TestCase):
    def test_completion_window_uses_the_previous_day_before_three_utc(self):
        publication = datetime(2026, 12, 17, 2, 10)
        before_deadline = datetime(2026, 12, 18, 2, 59, tzinfo=timezone.utc)
        at_deadline = before_deadline.replace(hour=3, minute=0)
        self.assertFalse(health_outcome("Completed", publication, 0, before_deadline)["alert_condition"])
        self.assertTrue(health_outcome("Completed", publication, 0, at_deadline)["alert_condition"])

    def test_failed_pending_and_missing_publications_require_attention(self):
        observed = datetime(2026, 12, 18, 3, 0, tzinfo=timezone.utc)
        publication = datetime(2026, 12, 18, 2, 20)
        for status, completed_at, pending in (
            ("Failed", publication, 0),
            ("InProgress", publication, 0),
            ("Completed", None, 0),
            ("Completed", publication, 1),
        ):
            with self.subTest(status=status, completed_at=completed_at, pending=pending):
                result = health_outcome(status, completed_at, pending, observed)
                self.assertTrue(result["alert_condition"])
                self.assertEqual(result["health_status"], "needs_attention")
        self.assertEqual(health_outcome("Completed", publication, 0, observed)["health_status"], "healthy")


if __name__ == "__main__":
    unittest.main()

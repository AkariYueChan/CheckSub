"""Category weights and rounded display values for the Mac overview chart."""
import math
import sys
import types
import unittest
from fractions import Fraction
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "App"))
sys.modules.setdefault("checksub_network", types.SimpleNamespace(get_quote=lambda _: None))
from ledger import category_breakdown


def shares(amounts, digits=2):
    return category_breakdown(amounts, sum(amounts.values(), Fraction()), digits)


class CategoryShareTest(unittest.TestCase):
    def test_empty_and_single_category(self):
        self.assertEqual(shares({}), [])
        self.assertEqual(shares({"书籍": Fraction(1, 1000)})[0]["fraction"], 1)

    def test_weights_use_full_converted_values(self):
        amounts = {"书籍": Fraction(2, 5), "音乐": Fraction(3, 5)}
        for places in (0, 2, 3):
            entries = shares(amounts, places)
            self.assertEqual([row["fraction"] for row in entries], [0.6, 0.4])
        self.assertEqual(shares(amounts, 0)[1]["amount"], "0")

    def test_positive_slice_below_display_precision(self):
        tiny = shares({"影音": Fraction(1000), "云存储": Fraction(1, 100)})[1]
        self.assertEqual(tiny["percent"], "0.00")
        self.assertGreater(tiny["fraction"], 0)
        self.assertLess(tiny["fraction"], 0.0001)

    def test_all_categories_remain_individually_visible(self):
        amounts = {"其他": Fraction(200), **{str(i): Fraction(10 - i) for i in range(8)}}
        result = shares(amounts)
        self.assertEqual([row["name"] for row in result], list(amounts))
        self.assertAlmostEqual(math.fsum(row["fraction"] for row in result), 1)
        self.assertEqual(result[-1]["amount"], "3.00")


if __name__ == "__main__":
    unittest.main()

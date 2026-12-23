"""Unit tests for dags/common/checks.py and the table rules. No Airflow needed.

    python3 -m unittest discover -s tests
"""
import runpy
import sys
import tempfile
import types
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "dags"))

from common import checks  # noqa: E402
from common.datasets import DAILY_RAW_TABLES  # noqa: E402

DATA = ROOT / "data"


def load_table_rules():
    """Run each DAG file with a fake builder and keep the arguments it passes."""
    rules = {}
    fake = types.ModuleType("common.pipeline")
    fake.build_dag = lambda **kwargs: rules.setdefault(kwargs["table"], kwargs)
    previous = sys.modules.get("common.pipeline")
    sys.modules["common.pipeline"] = fake
    try:
        for path in sorted((ROOT / "dags").glob("call_center_*_data_pipeline.py")):
            runpy.run_path(str(path))
    finally:
        if previous:
            sys.modules["common.pipeline"] = previous
        else:
            del sys.modules["common.pipeline"]
    return rules


class DatasetListTest(unittest.TestCase):
    def test_dbt_waits_for_exactly_the_daily_tables(self):
        daily = {table for table, rule in load_table_rules().items() if rule["daily"]}
        self.assertEqual(set(DAILY_RAW_TABLES), daily)
        self.assertEqual(len(DAILY_RAW_TABLES), len(set(DAILY_RAW_TABLES)))


class BranchTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.data = Path(temp.name)
        (self.data / "manifest.csv").write_text(
            "filename,date,row_count\nfull.csv,,1\nempty.csv,,0\ngone.csv,,0\n")
        (self.data / "full.csv").write_text("id\n1\n")
        (self.data / "empty.csv").write_text("id\n")
        (self.data / "extra.csv").write_text("id\n")

    def test_file_with_rows_is_loaded(self):
        self.assertEqual(checks.choose_branch(self.data, "full.csv"), "check_data")

    def test_day_without_rows_does_nothing(self):
        self.assertEqual(checks.choose_branch(self.data, "empty.csv"), "do_nothing")

    def test_missing_file_fails_even_without_rows(self):
        with self.assertRaises(FileNotFoundError):
            checks.choose_branch(self.data, "gone.csv")

    def test_file_not_in_manifest_fails(self):
        with self.assertRaises(ValueError):
            checks.choose_branch(self.data, "extra.csv")


class CheckFileTest(unittest.TestCase):
    columns = ["id", "talking", "score", "status"]

    def check(self, body, expected=1):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "t.csv"
            path.write_text("id,talking,score,status\n" + body)
            checks.check_file(path, self.columns, expected, ["id"], ["talking"],
                              {"score": (1, 5)})

    def test_dirty_status_and_empty_text_pass(self):
        self.check("1,0,5,Answered\n2,3,1,\n", expected=2)

    def test_broken_values_fail(self):
        for body in ["1,-1,5,x\n", "1,0,6,x\n", ",0,5,x\n", "1,0,5\n"]:
            with self.subTest(body=body), self.assertRaises(ValueError):
                self.check(body)

    def test_duplicate_key_and_wrong_count_fail(self):
        with self.assertRaises(ValueError):
            self.check("1,0,5,x\n1,0,5,x\n", expected=2)
        with self.assertRaises(ValueError):
            self.check("1,0,5,x\n", expected=2)


@unittest.skipUnless((DATA / "manifest.csv").is_file(), "run the generator first")
class GeneratedDataTest(unittest.TestCase):
    def test_every_file_passes_the_rules_of_its_dag(self):
        rules = load_table_rules()
        manifest = checks.read_manifest(DATA)
        self.assertEqual(set(rules), {name.split("/")[0] for name in manifest})
        for relative, rows in manifest.items():
            rule = rules[relative.split("/")[0]]
            self.assertEqual(rule["daily"], relative.count("/") == 2, relative)
            checks.check_file(
                DATA / relative, [name for name, _ in rule["schema"]], rows, rule["key"],
                rule.get("non_negative", ()), rule.get("ranges"))


if __name__ == "__main__":
    unittest.main()

import importlib.util
import tempfile
import unittest
from pathlib import Path


MODULE_PATH = Path(__file__).with_name("prepare_dataset.py")
SPEC = importlib.util.spec_from_file_location("prepare_dataset", MODULE_PATH)
prepare_dataset = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(prepare_dataset)


class DiscoverClipsTests(unittest.TestCase):
    def test_nested_bare_names_and_legacy_suffixes(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory)
            names = [
                "Fold1_part1/Fold1_part1/01/0.mov",
                "Fold1_part1/Fold1_part1/01/5.mov",
                "Fold1_part1/Fold1_part1/01/10.MOV",
                "Fold1_part1/Fold1_part1/04/0.mp4",
                "Fold1_part1/Fold1_part1/04/5.mp4",
                "Fold1_part1/Fold1_part1/04/10.mp4",
                "legacy/01_0.mp4",
                "legacy/01_5.MP4",
                "legacy/01_10.mp4",
                "legacy/01.mp4",
                "legacy/01_15.mp4",
                "legacy/01_0.txt",
            ]
            for name in names:
                path = source / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()

            with self.assertLogs(prepare_dataset.log, level="WARNING") as warnings:
                plan = prepare_dataset.discover_clips(source, None)

            self.assertEqual(len(warnings.output), 2)
            self.assertEqual(plan["alert"], [source / name for name in (names[0], names[3], names[6])])
            self.assertEqual(plan["low_vigilant"], [source / name for name in (names[1], names[4], names[7])])
            self.assertEqual(plan["drowsy"], [source / name for name in (names[2], names[5], names[8])])
            with self.assertLogs(prepare_dataset.log, level="WARNING"):
                limited = prepare_dataset.discover_clips(source, 1)
            self.assertEqual(limited, {cls: clips[:1] for cls, clips in plan.items()})


if __name__ == "__main__":
    unittest.main()

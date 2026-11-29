#!/usr/bin/env python3
"""Binary pack safety tests. / Перевірки цілісності двійкових пакетів."""
import importlib.util
from pathlib import Path
import struct
import sys
import hashlib
import io
import json
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("keyboard_build", Path(__file__).with_name("keyboard-build.py"))
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class KeyboardPackTests(unittest.TestCase):
    def test_phrase_hints_reject_words_absent_from_existing_pack(self):
        with tempfile.TemporaryDirectory() as temporary, patch.object(builder, 'OUT', Path(temporary)):
            (builder.OUT / 'lexicon-en.twlx').write_bytes(self.data)
            builder.validate_phrase_vocabulary({'en': {'phrases': {'say': ['hello']}}})
            with self.assertRaisesRegex(ValueError, 'Phrase words missing'):
                builder.validate_phrase_vocabulary({'en': {'phrases': {'say': ['zzztacetphrasefixture']}}})

    def test_phrase_hints_accept_bounded_normalized_contexts(self):
        builder.validate_phrase_hints({'ru': {'phrases': {'пойду': ['прогуляюсь'], 'пойду на': ['прогулку']}}})

    def test_phrase_hints_reject_invalid_or_unbounded_data(self):
        for phrases in [{'Я пойду': ['прогуляюсь']}, {'я пойду на': ['прогулку']},
                        {'пойду  на': ['прогулку']}, {'пойду': ['прогуляюсь'] * 9},
                        {'пойду': ['прогуляюсь', 'прогуляюсь']}, {'пойду': ['два слова']},
                        {'пойду': ['']}, {'пойду': []}]:
            with self.subTest(phrases=phrases), self.assertRaises(ValueError):
                builder.validate_phrase_hints({'ru': {'phrases': phrases}})

    def setUp(self):
        self.words = {"привіт": 5000, "привід": 3000, "п'ять": 4000, "їжа": 3500, "hello": 6000, "नमस्ते": 4200}
        self.data, self.info = builder.make_pack(self.words)

    def test_independent_input_order_produces_identical_pack(self):
        other, _ = builder.make_pack(dict(reversed(list(self.words.items()))))
        self.assertEqual(self.data, other)
        self.assertEqual(self.info["terms"], len(self.words))

    def test_normalization_preserves_apostrophes_accents_and_marks(self):
        self.assertEqual(builder.normalized("П’ЯТЬ"), "п'ять")
        self.assertEqual(builder.normalized("cafe\u0301"), "café")
        self.assertTrue(builder.valid_word("नमस्ते"))
        for invalid in ["a@example", "https://site", "word9", "'word", "word-", "a b", "a" * 49]:
            self.assertFalse(builder.valid_word(invalid))

    def test_invalid_header_and_truncated_data_fail_fast(self):
        for invalid in [b"", self.data[:31], b"X" + self.data[1:], self.data[:-1]]:
            with self.assertRaises(ValueError):
                builder.validate_pack(invalid)

    def test_invalid_child_pointer_is_rejected(self):
        invalid = bytearray(self.data)
        struct.pack_into("<I", invalid, 32 + 4, 0xFFFFFFFE)
        with self.assertRaises(ValueError):
            builder.validate_pack(invalid)

    def test_child_cycle_is_rejected(self):
        invalid = bytearray(self.data)
        child = struct.unpack_from("<I", invalid, 36)[0]
        struct.pack_into("<I", invalid, 32 + 20 * child + 8, child)
        with self.assertRaises(ValueError):
            builder.validate_pack(invalid)

    def test_wrong_subtree_maximum_is_rejected(self):
        invalid = bytearray(self.data)
        current = struct.unpack_from("<I", invalid, 48)[0]
        struct.pack_into("<I", invalid, 48, (current + 1) % len(self.words))
        with self.assertRaises(ValueError):
            builder.validate_pack(invalid)

    def test_corpus_provenance_hash_does_not_replace_output_hash(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            raw = b"1\tgood morning\n2\tgood morning\n"
            with tarfile.open(root / "en.tar.gz", "w:gz") as archive:
                info = tarfile.TarInfo("fixture-sentences.txt")
                info.size = len(raw)
                archive.addfile(info, io.BytesIO(raw))
            expected = hashlib.sha256((root / "en.tar.gz").read_bytes()).hexdigest()
            source = {"license": "CC-BY-4.0", "url": "https://downloads.wortschatz-leipzig.de/corpora/fixture.tar.gz", "sha256": expected}
            (root / "en.source.json").write_text(json.dumps(source))
            context, provenance = builder.build_context("en", {"good": 6000, "morning": 5000}, {}, root)
            self.assertEqual(context, {"good": [{"word": "morning", "count": 2}]})
            self.assertEqual(provenance["source_sha256"], expected)
            self.assertNotIn("sha256", provenance)
            self.assertEqual(provenance["processed_sentences"], 2)

    def test_unapproved_corpus_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "en.tar.gz").write_bytes(b"unused")
            source = {"license": "CC-BY-NC-4.0", "url": "https://example.invalid/corpus", "sha256": "bad"}
            (root / "en.source.json").write_text(json.dumps(source))
            with self.assertRaises(ValueError):
                builder.build_context("en", {}, {}, root)


if __name__ == "__main__":
    unittest.main()

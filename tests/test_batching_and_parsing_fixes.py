"""
Regression tests for generator failures seen in CI:

- Large files (global_defs.rb: 190 undocumented anchors) overflowed the
  provider's output-token limit; the truncated tool call came back as "{}"
  and the file failed on every run.
- A "comments" value returned as a JSON-encoded string crashed insert_comments
  with "'str' object has no attribute 'get'".
- Constant anchors whose value contains lowercase text (most regex constants)
  were never matched, so their docs were silently dropped.
"""

import re

import pytest

from providers import OutputTruncatedError


def make_source(n_methods):
    lines = ["module Big"]
    for i in range(n_methods):
        lines += [f"  def m{i}(x)", "    x", "  end"]
    lines.append("end")
    return "\n".join(lines) + "\n"


class ScriptedProvider:
    """Answers like a model that truncates when asked for more than `limit` anchors."""

    def __init__(self, limit):
        self.limit = limit
        self.calls = []

    def generate(self, prompt, system_prompt=None):
        targets = re.findall(r"^   - line (\d+): (.*)$", prompt, re.M)
        self.calls.append(len(targets))
        if len(targets) > self.limit:
            raise OutputTruncatedError("hit max_tokens")
        import json
        return json.dumps({"comments": [
            {"line_number": int(n), "anchor": sig.split("(")[0], "indent": 2,
             "comment": f"# Doc for {sig.split('(')[0]}."}
            for n, sig in targets
        ]})


@pytest.fixture
def gen(generator_instance, tmp_path, monkeypatch):
    generator_instance.output_dir = tmp_path
    monkeypatch.setattr(generator_instance, "_max_anchors_per_request", lambda: 10)
    return generator_instance


class TestAnchorBatching:
    def test_large_file_split_into_batches(self, gen, tmp_path):
        src = tmp_path / "big.rb"
        src.write_text(make_source(25))
        gen.provider = ScriptedProvider(limit=100)

        result = gen.process_file(src)

        # 26 anchors (module + 25 defs) in batches of 10
        assert gen.provider.calls == [10, 10, 6]
        assert result.count("# Doc for def m") == 25
        assert "big.rb" not in gen.failed_files

    def test_truncated_batch_is_halved_and_retried(self, gen, tmp_path):
        src = tmp_path / "big.rb"
        src.write_text(make_source(25))
        gen.provider = ScriptedProvider(limit=4)

        result = gen.process_file(src)

        assert gen.provider.calls[:3] == [10, 5, 2]
        assert max(c for c in gen.provider.calls) == 10
        assert result.count("# Doc for def m") == 25
        # Code lines are untouched
        stripped = "\n".join(l for l in result.split("\n") if "# Doc for" not in l)
        assert stripped == src.read_text()

    def test_single_anchor_still_truncated_fails_file(self, gen, tmp_path):
        src = tmp_path / "big.rb"
        src.write_text(make_source(3))
        gen.provider = ScriptedProvider(limit=0)

        assert gen.process_file(src) is None
        assert "big.rb" in gen.failed_files

    def test_force_regenerate_truncation_fails_cleanly(self, gen, tmp_path):
        src = tmp_path / "big.rb"
        src.write_text(make_source(3))
        gen.force_regenerate = True

        class Truncating:
            def generate(self, prompt, system_prompt=None):
                raise OutputTruncatedError("hit max_tokens")

        gen.provider = Truncating()
        assert gen.process_file(src) is None
        assert "big.rb" in gen.failed_files


class TestCommentNormalization:
    def test_comments_as_json_string(self, generator_instance):
        response = ('{"comments": "[{\\"line_number\\": 2, \\"anchor\\": \\"def foo\\", '
                    '\\"indent\\": 2, \\"comment\\": \\"# Does foo.\\"}]"}')
        comments = generator_instance.extract_comments_json(response)
        assert comments == [{"line_number": 2, "anchor": "def foo", "indent": 2,
                             "comment": "# Does foo."}]

    def test_non_dict_entries_dropped(self, generator_instance):
        response = ('{"comments": ["stray", 3, {"line_number": 2, "anchor": "def foo", '
                    '"indent": 2, "comment": "# x"}]}')
        comments = generator_instance.extract_comments_json(response)
        assert comments == [{"line_number": 2, "anchor": "def foo", "indent": 2, "comment": "# x"}]

    def test_empty_object_is_a_parse_failure(self, generator_instance):
        assert generator_instance.extract_comments_json("{}") is None

    def test_insert_comments_tolerates_junk_entries(self, generator_instance):
        src = "class A\n  def foo\n  end\nend\n"
        comments = ["junk", {"line_number": "2", "anchor": "def foo", "comment": "# Foo."},
                    {"line_number": "abc", "anchor": "def foo", "comment": "# Bad."}]
        result = generator_instance.insert_comments(src, comments)
        assert result == "class A\n  # Foo.\n  def foo\n  end\nend\n"


class TestConstantAnchors:
    LINES = [
        '          REVEALED_FORCED = /<pushBold\\/>\\w+ <a exist="(?<id>\\d+)">/',
        '          REVEALED_FORCED_OUT = /<pushBold\\/>\\w+ is forced out/',
        "        OWN_PREPARE = %r{<spell exist=['\"]spell['\"]>(?<spell>[^<]*)</spell>}.freeze",
        "    if REVEALED_FORCED == x",
        "    Lich::Config::TIMEOUT ||= 30",
    ]

    def matches(self, gen, anchor):
        return [i for i, line in enumerate(self.LINES) if gen.soft_match_anchor(anchor, line)]

    def test_regex_constant_with_reescaped_value(self, generator_instance):
        # Model re-escaped \/> as \/\>; must still match by name, and only line 0
        assert self.matches(generator_instance, 'REVEALED_FORCED = /<pushBold\\/\\>\\w+ <a exist="(?<i') == [0]

    def test_bare_name_does_not_match_longer_name_or_comparison(self, generator_instance):
        assert self.matches(generator_instance, "REVEALED_FORCED") == [0]

    def test_percent_r_constant(self, generator_instance):
        assert self.matches(generator_instance, "OWN_PREPARE = %r{<spell exist=['\"]spell") == [2]

    def test_namespaced_or_equals(self, generator_instance):
        assert self.matches(generator_instance, "TIMEOUT ||= 30") == [4]

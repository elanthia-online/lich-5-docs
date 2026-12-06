"""
Provider-level tests: the google-genai migration, and that every provider
reports a max-tokens stop as OutputTruncatedError instead of returning an
incomplete body.
"""

from types import SimpleNamespace

import pytest

from providers import OutputTruncatedError

genai_types = pytest.importorskip("google.genai.types")


def gemini_response(text, finish_reason):
    return genai_types.GenerateContentResponse(
        candidates=[genai_types.Candidate(
            content=genai_types.Content(role="model", parts=[genai_types.Part(text=text)]),
            finish_reason=finish_reason,
        )],
        usage_metadata=genai_types.GenerateContentResponseUsageMetadata(
            prompt_token_count=10, candidates_token_count=5),
    )


@pytest.fixture
def gemini(monkeypatch):
    from providers.gemini import GeminiProvider
    from providers.base import ProviderConfig
    monkeypatch.setenv("GEMINI_API_KEY", "test-key")
    provider = GeminiProvider(ProviderConfig(name="gemini", model="gemini-2.5-flash",
                                             max_tokens=1234, requests_per_minute=None,
                                             requests_per_day=None))
    calls = []

    def respond_with(response):
        def fake_generate_content(**kwargs):
            calls.append(kwargs)
            return response
        monkeypatch.setattr(provider.client.models, "generate_content", fake_generate_content)

    provider.respond_with = respond_with
    provider.calls = calls
    return provider


class TestGeminiProvider:
    def test_request_shape(self, gemini):
        gemini.respond_with(gemini_response('{"comments": []}', "STOP"))

        assert gemini.generate("user prompt", "system prompt") == '{"comments": []}'

        call = gemini.calls[0]
        assert call["model"] == "gemini-2.5-flash"
        assert call["contents"] == "user prompt"
        config = call["config"]
        assert config.system_instruction == "system prompt"
        assert config.max_output_tokens == 1234
        assert config.response_mime_type == "application/json"
        assert config.response_json_schema["required"] == ["comments"]
        assert {s.threshold.name for s in config.safety_settings} == {"BLOCK_ONLY_HIGH"}
        # Thinking is off by default: thought tokens count against max_tokens
        assert config.thinking_config.thinking_budget == 0

    def test_thinking_budget_none_omits_thinking_config(self, gemini, monkeypatch):
        import providers.gemini as gemini_module
        monkeypatch.setattr(gemini_module, "_get_thinking_budget", lambda: None)
        gemini.respond_with(gemini_response('{"comments": []}', "STOP"))
        gemini.generate("prompt")
        assert gemini.calls[0]["config"].thinking_config is None

    def test_max_tokens_raises_truncated(self, gemini):
        gemini.respond_with(gemini_response('{"comments": [', "MAX_TOKENS"))
        with pytest.raises(OutputTruncatedError):
            gemini.generate("prompt")

    def test_rate_limit_detection(self):
        from google.genai import errors
        import providers.gemini as gemini_module
        assert gemini_module._is_rate_limit_error(errors.ClientError(429, {"error": {"message": "slow down"}}))
        assert not gemini_module._is_rate_limit_error(errors.ClientError(400, {"error": {"message": "bad"}}))


class TestAnthropicProvider:
    @pytest.fixture
    def claude(self, monkeypatch):
        pytest.importorskip("anthropic")
        from providers.anthropic_provider import AnthropicProvider
        from providers.base import ProviderConfig
        monkeypatch.setenv("ANTHROPIC_API_KEY", "test-key")
        return AnthropicProvider(ProviderConfig(name="anthropic", model="claude-haiku-4-5",
                                                max_tokens=100))

    def fake_response(self, tool_input, stop_reason):
        block = SimpleNamespace(type="tool_use", name="generate_yard_documentation", input=tool_input)
        return SimpleNamespace(content=[block], stop_reason=stop_reason,
                               usage=SimpleNamespace(input_tokens=10, output_tokens=100))

    def test_max_tokens_raises_truncated(self, claude, monkeypatch):
        monkeypatch.setattr(claude.client.messages, "create",
                            lambda **kw: self.fake_response({}, "max_tokens"))
        with pytest.raises(OutputTruncatedError):
            claude.generate("prompt")

    def test_complete_tool_call_returned(self, claude, monkeypatch):
        monkeypatch.setattr(claude.client.messages, "create",
                            lambda **kw: self.fake_response({"comments": []}, "tool_use"))
        assert claude.generate("prompt") == '{"comments": []}'

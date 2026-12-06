"""
Google Gemini Provider Implementation
Uses the google-genai SDK (the successor to the deprecated google-generativeai)
"""

import os
import logging
import time
from typing import Optional
from .base import LLMProvider, ProviderConfig, OutputTruncatedError

# Import config for structured output settings
try:
    from config import get_config, get_provider_config
    HAS_CONFIG = True
except ImportError:
    HAS_CONFIG = False

logger = logging.getLogger(__name__)

# Lazy import to avoid dependency issues when not using Gemini
genai = None
genai_types = None
genai_errors = None


def _get_structured_output_enabled() -> bool:
    """Check if structured output is enabled for Gemini."""
    if HAS_CONFIG:
        try:
            cfg = get_provider_config('gemini')
            return cfg.structured_output
        except Exception:
            pass
    return True  # Default to enabled


def _get_json_schema() -> dict:
    """Get the JSON schema for structured output."""
    if HAS_CONFIG:
        try:
            config = get_config()
            return config.json_schema.get('schema', {})
        except Exception:
            pass
    # Default schema
    return {
        "type": "object",
        "properties": {
            "comments": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "line_number": {"type": "integer"},
                        "anchor": {"type": "string"},
                        "indent": {"type": "integer"},
                        "comment": {"type": "string"},
                    },
                    "required": ["line_number", "anchor", "indent", "comment"],
                },
            },
        },
        "required": ["comments"],
    }


def _get_thinking_budget() -> Optional[int]:
    """
    Thinking token budget for Gemini (config: providers.gemini.thinking_budget).

    Gemini 2.5 models think by default and thinking tokens count against
    max_output_tokens, so the default is 0 (off). None means "don't send a
    thinking_config", for models that reject a zero budget.
    """
    if HAS_CONFIG:
        try:
            return get_provider_config('gemini').thinking_budget
        except Exception:
            pass
    return 0


def _is_rate_limit_error(error: Exception) -> bool:
    """True for HTTP 429 / RESOURCE_EXHAUSTED responses from the Gemini API."""
    if genai_errors is not None and isinstance(error, genai_errors.APIError):
        if error.code == 429:
            return True
    text = str(error).lower()
    return "429" in text or "resource exhausted" in text or "resource_exhausted" in text


class GeminiProvider(LLMProvider):
    """Google Gemini provider with free tier optimization"""

    # Code is routinely flagged by the default safety filters (exploit-like
    # regexes, "kill"/"attack" in game combat code), so only block high risk.
    SAFETY_CATEGORIES = (
        "HARM_CATEGORY_HARASSMENT",
        "HARM_CATEGORY_HATE_SPEECH",
        "HARM_CATEGORY_SEXUALLY_EXPLICIT",
        "HARM_CATEGORY_DANGEROUS_CONTENT",
    )

    def __init__(self, config: Optional[ProviderConfig] = None):
        # Defaults mirror config.yaml (gemini-2.0-flash-exp was retired)
        if config is None:
            config = ProviderConfig(
                name="gemini",
                model="gemini-2.5-flash",
                max_tokens=16384,
                temperature=0.0,
                # ACTUAL free tier limits (much lower than documented!)
                # Being conservative to avoid 429 errors
                requests_per_minute=8,   # Setting to 8/min to be safe (actual limit ~10)
                requests_per_day=150,    # Setting to 150/day to be safe (actual limit ~200)
                # No costs for free tier
                cost_per_1m_input=0,
                cost_per_1m_output=0
            )

        super().__init__(config)

        # Lazy import Gemini
        global genai, genai_types, genai_errors
        if genai is None:
            try:
                from google import genai as _genai
                from google.genai import types as _types
                from google.genai import errors as _errors
            except ImportError:
                raise ImportError(
                    "google-genai package not installed. "
                    "Install with: pip install google-genai"
                )
            genai, genai_types, genai_errors = _genai, _types, _errors

        # Initialize Gemini
        api_key = config.api_key or os.environ.get('GEMINI_API_KEY')
        if not api_key:
            raise ValueError("GEMINI_API_KEY not found in environment or config")

        # Pin the API version: google-genai 3.x defaults to v1 while older
        # releases use v1beta. v1beta has long supported systemInstruction and
        # responseJsonSchema, and pinning keeps requests identical across the
        # SDK versions requirements.txt allows.
        self.client = genai.Client(
            api_key=api_key,
            http_options=genai_types.HttpOptions(api_version="v1beta"),
        )

        self.safety_settings = [
            genai_types.SafetySetting(category=category, threshold="BLOCK_ONLY_HIGH")
            for category in self.SAFETY_CATEGORIES
        ]

    def _build_config(self, system_prompt: Optional[str], use_structured: bool):
        """Build the GenerateContentConfig for one request."""
        kwargs = {
            "max_output_tokens": self.config.max_tokens,
            "temperature": self.config.temperature,
            "safety_settings": self.safety_settings,
        }
        if system_prompt:
            kwargs["system_instruction"] = system_prompt
        thinking_budget = _get_thinking_budget()
        if thinking_budget is not None:
            kwargs["thinking_config"] = genai_types.ThinkingConfig(thinking_budget=thinking_budget)
        if use_structured:
            kwargs["response_mime_type"] = "application/json"
            # response_json_schema takes standard JSON Schema (including
            # additionalProperties), so the shared schema in config.yaml is
            # used as-is; the older response_schema field rejects it.
            kwargs["response_json_schema"] = _get_json_schema()
        return genai_types.GenerateContentConfig(**kwargs)

    def generate(self, prompt: str, system_prompt: Optional[str] = None) -> str:
        """
        Generate documentation using Gemini

        Args:
            prompt: The user prompt
            system_prompt: Optional system prompt (sent as the system instruction)

        Returns:
            Generated documentation text

        Raises:
            OutputTruncatedError: if the response stopped at max_output_tokens
        """
        # Check quotas before making request
        daily_limit = self.config.requests_per_day
        if daily_limit and self.daily_request_count >= daily_limit:
            raise Exception(
                f"Daily quota exhausted ({daily_limit} requests). "
                f"Wait until tomorrow or switch to another provider."
            )

        # Enforce rate limiting
        self._enforce_rate_limit()

        # Retry logic with exponential backoff for 429 errors
        max_retries = 5
        base_delay = 30  # Start with 30 seconds (more conservative)

        use_structured = _get_structured_output_enabled()
        request_config = self._build_config(system_prompt, use_structured)
        quota_note = f"{self.daily_request_count}/{daily_limit} daily" if daily_limit else f"{self.request_count} total"

        for attempt in range(max_retries):
            try:
                mode = " with JSON schema" if use_structured else ""
                logger.info(f"Sending request to Gemini ({quota_note}){mode}")

                response = self.client.models.generate_content(
                    model=self.config.model,
                    contents=prompt,
                    config=request_config,
                )

                candidate = response.candidates[0] if response.candidates else None
                finish_reason = getattr(candidate, 'finish_reason', None)
                result_text = response.text or ""

                # Track usage (no cost for free tier)
                self._track_cost((system_prompt or "") + prompt, result_text)

                usage = getattr(response, 'usage_metadata', None)
                if usage is not None:
                    thoughts = getattr(usage, 'thoughts_token_count', None)
                    thinking_note = f" (+{thoughts} thinking)" if thoughts else ""
                    logger.info(f"Gemini response: {usage.prompt_token_count} input tokens, "
                                f"{usage.candidates_token_count} output tokens{thinking_note}")

                if finish_reason == genai_types.FinishReason.MAX_TOKENS:
                    raise OutputTruncatedError(
                        f"Gemini hit max_output_tokens ({self.config.max_tokens}); response is incomplete"
                    )
                if not result_text:
                    block_reason = getattr(getattr(response, 'prompt_feedback', None), 'block_reason', None)
                    raise Exception(
                        f"Gemini returned no text (finish_reason={finish_reason}, block_reason={block_reason})"
                    )

                # Log remaining quota
                if daily_limit:
                    remaining = daily_limit - self.daily_request_count
                    if remaining < 100:
                        logger.warning(f"⚠️  Low quota warning: {remaining} requests remaining today")

                return result_text

            except OutputTruncatedError:
                raise
            except Exception as e:
                error_str = str(e)
                logger.error(f"Gemini API error: {error_str}")

                if _is_rate_limit_error(e):
                    if attempt < max_retries - 1:
                        # Exponential backoff: 30s, 60s, 120s, 240s, 480s
                        delay = base_delay * (2 ** attempt)
                        logger.warning(f"Rate limited (429). Retrying in {delay} seconds... (attempt {attempt + 1}/{max_retries})")
                        time.sleep(delay)
                        continue
                    logger.error(f"Max retries ({max_retries}) reached. Still getting rate limited.")
                    raise Exception(
                        f"Gemini rate limit exceeded after {max_retries} retries. "
                        f"This may indicate you've hit a burst limit or daily quota. "
                        f"Try: 1) Wait a few minutes, 2) Use mock provider for testing, "
                        f"3) Check your API quotas at https://aistudio.google.com/apikey"
                    )

                # Check for quota errors
                if "quota" in error_str.lower():
                    raise Exception(
                        f"Gemini quota exceeded. Daily limit: {daily_limit}. "
                        f"Consider waiting or switching to another provider."
                    )
                raise

    def estimate_job_feasibility(self, num_files: int, avg_chunks_per_file: int = 1) -> dict:
        """
        Estimate if a documentation job will fit within quotas

        Args:
            num_files: Number of files to process
            avg_chunks_per_file: Average chunks per file (for large files)

        Returns:
            Dictionary with feasibility analysis
        """
        total_requests = num_files * avg_chunks_per_file
        requests_remaining = self.config.requests_per_day - self.daily_request_count

        can_complete = total_requests <= requests_remaining
        time_estimate = total_requests * (60 / self.config.requests_per_minute) / 60  # in minutes

        return {
            "total_requests_needed": total_requests,
            "requests_remaining_today": requests_remaining,
            "can_complete_today": can_complete,
            "estimated_time_minutes": round(time_estimate, 1),
            "recommendation": (
                "✅ Job can be completed within free tier limits" if can_complete
                else f"❌ Job requires {total_requests} requests but only {requests_remaining} remaining today. "
                     f"Consider splitting the job or waiting until tomorrow."
            )
        }
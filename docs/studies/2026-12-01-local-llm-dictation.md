# Study: cleaning up dictation with a local LLM (2026-12-01)

Result: dropped. The model was removed after the test. Kept as a reference for later local-model ideas.

## Question

Can a small local model polish VoiceInk's Korean dictation (filler words, spacing, English dev terms) well enough to replace a cloud service such as Typeless?

## Setup

- MacBook Pro, M5 Pro, 48 GB memory
- Ollama 0.40.19 (Metal, MLX runner), model `gemma4:e4b` (9.5 GB download, about 4B effective parameters)
- VoiceInk: Whisper large-v3-turbo, Korean, realtime off; AI Enhancement with provider Ollama and a custom prompt

## Results

Text-only test: six typed sentences that imitate dictation, sent to the Ollama chat API at temperature 0.

| | Time |
|---|---|
| First request (model load) | 9.3 s |
| Later requests | 0.2–0.8 s each |

- Meaning was preserved in all six. Redis, Kafka, Paseo, Linear, Slack, GitHub and PR were written in English as asked.
- Minor misses: "HammerSpoon" instead of Hammerspoon, "Reload" capitalised.

Live dictation test through VoiceInk:

| Spoken | Whisper | After Gemma (0.63 s) |
|---|---|---|
| 보이스잉크에서 젬마로 다듬기 활성화 | 당신은 그에서 제모로 다듬기 활성화 | 당신은 그것에서 제모로 다듬기 활성화 |
| 지금은 보이스잉크 하는 중입니다 | 지금은 보이스링크 하는 얘기입니다 | (enhancement not yet enabled) |

- Enhancement does nothing until a prompt is selected in the mode. "No prompts available" silently skips it.

## Findings

1. Dictation errors come from speech recognition, not text cleanup. Whisper turns English product names spoken in Korean into similar-sounding Korean words. A text model cannot recover words it never received.
2. The small model sometimes makes a wrong transcript read more naturally ("그에서" → "그것에서") despite an instruction to leave uncertain words. That hides errors instead of fixing them.
3. Latency is fine once loaded. The cold start (about 6–9 s) after Ollama unloads an idle model is noticeable.
4. Everything runs locally: no cost and no data leaves the Mac, but it holds about 9 GB of memory while loaded.

## Where a local model could fit later

Short, frequent, low-risk text work where a mistake is visible and cheap: one-line summaries for notifications, session titles. Not decisions, approvals or anything that drops input.

A local pre-filter in front of the HQ intake was considered and not built: the gateway delivered 28 events in about 8 hours on 2026-12-01, so there is little to save, and a wrong "ignore" would hide a message from the secretary. Rule-based filters in `gateway/src/events.ts` come first if volume grows.

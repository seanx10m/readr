# Is Qwen3-TTS-12Hz-1.7B-Base still the best open-weight Qwen TTS? (2026-11-27)

Question: as of late November 2026, is `Qwen3-TTS-12Hz-1.7B-Base` (bf16, mlx-audio, Apple M5 Max) still the newest and best open-weight Qwen/Alibaba TTS for zero-shot cloning of one speaker, and does it stream?

Method: primary sources only (Hugging Face API and model cards, QwenLM and Blaizzy GitHub repos via `gh api`, arXiv, Alibaba Cloud docs).
Anything seen only in search-engine snippets is marked **[snippet only]**.

## Short answer

Yes, keep it.
Qwen has not released any open-weight TTS checkpoint since the 2026-01-22 Qwen3-TTS drop; every newer Qwen speech model is hosted-API-only.
The newest Alibaba open-weight cloning TTS is Fun-CosyVoice3-0.5B-2512 (December 2025), which is older, smaller, and not supported by mlx-audio.

## Candidates

### 1. Qwen3-TTS-12Hz family (what we run)

- Released 2026-01-22 ([QwenLM/Qwen3-TTS README, News](https://github.com/QwenLM/Qwen3-TTS)); the HF repos were created 2026-01-21 ([HF API, author=Qwen](https://huggingface.co/api/models?author=Qwen&search=TTS)).
- Released checkpoints: `12Hz-1.7B-Base`, `12Hz-1.7B-CustomVoice`, `12Hz-1.7B-VoiceDesign`, `12Hz-0.6B-Base`, `12Hz-0.6B-CustomVoice`, plus `Qwen3-TTS-Tokenizer-12Hz` ([HF Qwen3-TTS collection](https://huggingface.co/collections/Qwen/qwen3-tts)).
- No newer checkpoint of any of these exists: the HF API lists only those six Qwen TTS repos, and the repo's last commit is a 2026-03-17 fine-tuning fix, with no new release since ([HF API](https://huggingface.co/api/models?author=Qwen&search=TTS); [Qwen3-TTS commits](https://github.com/QwenLM/Qwen3-TTS/commits/main)).
- License: Apache 2.0 ([model card](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-Base); [arXiv 2601.15621](https://arxiv.org/abs/2601.15621)).
- Cloning: only the Base models clone, and they are described as "capable of 3-second rapid voice clone from user audio input" ([README model table](https://github.com/QwenLM/Qwen3-TTS)).
- Cloning needs `ref_audio` plus its transcript `ref_text`; `x_vector_only_mode=True` drops the transcript requirement, but "cloning quality may be reduced" ([README, Voice Clone](https://github.com/QwenLM/Qwen3-TTS)).
- VoiceDesign creates a voice from a text description, and CustomVoice uses 9 preset timbres; neither clones from reference audio ([README model table](https://github.com/QwenLM/Qwen3-TTS)).
- Cloning quality, per Qwen's own numbers: on the Seed-TTS test set, 12Hz-1.7B-Base scores 0.77 WER (zh) and 1.24 WER (en), against CosyVoice 3 at 0.71 and 1.45 ([README, Speech Generation Benchmarks](https://github.com/QwenLM/Qwen3-TTS)).
- On Qwen's multilingual set, 12Hz-1.7B-Base has the best English speaker similarity of the four Qwen3-TTS variants, at 0.829 SIM, against 0.815 for 25Hz-1.7B, 0.756 for MiniMax, and 0.613 for ElevenLabs ([README, multilingual table](https://github.com/QwenLM/Qwen3-TTS)).
- An MLX build exists in bf16, 8, 6, 5, and 4 bit, uploaded 2026-01-22 ([mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16)).

### 2. Qwen3-TTS-25Hz variants (described, never released)

- The technical report describes a 25Hz single-codebook tokenizer and models alongside the 12Hz ones ([arXiv 2601.15621](https://arxiv.org/abs/2601.15621)).
- The README benchmarks `25Hz-0.6B-Base`, `25Hz-1.7B-Base`, and `25Hz-1.7B-CustomVoice`, but says "Other models mentioned in the technical report will be released in the near future" ([README](https://github.com/QwenLM/Qwen3-TTS)).
- As of today, no 25Hz checkpoint exists on HF, from Qwen or anyone else ([HF search "Qwen3-TTS-25Hz"](https://huggingface.co/api/models?search=Qwen3-TTS-25Hz)).
- It would not be an upgrade for us anyway: in Qwen's own tables it is worse than 12Hz-1.7B on Seed-TTS WER (1.10 / 1.49 vs 0.77 / 1.24) ([README](https://github.com/QwenLM/Qwen3-TTS)).
- No "Flash" open checkpoint exists in the Qwen3-TTS family.

### 3. Qwen-Audio-3.x TTS (hosted API only)

- Qwen-Audio-3.1-TTS-Flash is a Model Studio service for "real-time interactions" with "streaming speech synthesis and a range of system voices," sold per token through WebSocket and HTTP APIs ([Alibaba Cloud docs](https://www.alibabacloud.com/help/en/model-studio/qwen-audio-3-1-tts-flash)).
- That page mentions no weight download and no voice cloning ([Alibaba Cloud docs](https://www.alibabacloud.com/help/en/model-studio/qwen-audio-3-1-tts-flash)).
- Qwen-Audio-3.1 launched around 2026-09-23 with five models and price cuts **[snippet only]** ([digg](https://digg.com/ai/hftut7bc)), and a 2026-11-26 update raised TTS coverage to 65 languages **[snippet only]** ([emergent.sh](https://emergent.sh/news/alibaba-qwen-audio-3-1-now-supports-65-tts)).
- A Qwen-Audio-3.0-TTS launched in July 2026 **[snippet only]** ([alternativeto](https://alternativeto.net/news/2026/7/alibaba-launches-qwen-audio-3-0-tts-for-efficient-robust-and-consistent-text-to-speech/)).
- None of these appear on huggingface.co/Qwen, so they cannot run locally ([huggingface.co/Qwen](https://huggingface.co/Qwen)).
- An OpenRouter listing dates "Qwen3 TTS 1.7B" to 2026-11-20 **[snippet only]** ([OpenRouter](https://openrouter.ai/qwen/qwen3-tts-1.7b)); that is a hosted listing of the January model, not a new checkpoint.

### 4. Qwen3-Omni-30B-A3B (speech output, no cloning)

- Released September 2025, Apache 2.0, with real-time streaming text and speech output ([model card](https://huggingface.co/Qwen/Qwen3-Omni-30B-A3B-Instruct)).
- Speech output uses three fixed speakers (Ethan, Chelsie, Aiden), with no voice cloning, so it cannot do our job ([model card](https://huggingface.co/Qwen/Qwen3-Omni-30B-A3B-Instruct)).
- The QwenLM repo has had no push since 2026-04-23, and there is no Qwen3.5-Omni or Qwen4-Omni open checkpoint ([GitHub API, QwenLM repos](https://github.com/QwenLM/Qwen3-Omni); [HF API, author=Qwen, search=Omni](https://huggingface.co/api/models?author=Qwen&search=Omni)).
- The newer Qwen-Live-Harness repo (2026-09) is "powered by the Qwen Omni Realtime API," which is hosted, not weights ([QwenLM/Qwen-Live-Harness](https://github.com/QwenLM/Qwen-Live-Harness)).

### 5. Fun-CosyVoice3-0.5B-2512 (Alibaba Tongyi / FunAudioLLM)

- Uploaded 2025-12-11, 0.5B, Apache 2.0, with a base and an RL variant ([model card](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512)).
- It does zero-shot and cross-lingual cloning: transcript optional (cross-lingual mode takes only `ref_audio`, and zero-shot mode adds `ref_text` for "better quality with transcription") ([model card](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512); [mlx-community card](https://huggingface.co/mlx-community/Fun-CosyVoice3-0.5B-2512-fp16)).
- It has bi-streaming (text in and audio out), with latency "as low as 150ms" ([model card](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512)).
- On its own CV3 table it scores 78.0 / 71.8 SIM (zh / en), and the RL variant scores 0.81 / 1.68 WER ([model card](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512)).
- Qwen's table, on the same Seed-TTS set, has 12Hz-1.7B-Base ahead on English WER (1.24 vs 1.45) ([Qwen3-TTS README](https://github.com/QwenLM/Qwen3-TTS)).
- Its MLX builds (fp16, 8 bit, 4 bit) target `mlx-audio-plus`, a separate fork, not Blaizzy/mlx-audio, which has no `cosyvoice` model directory ([mlx-community card](https://huggingface.co/mlx-community/Fun-CosyVoice3-0.5B-2512-fp16); [mlx-audio tts/models](https://github.com/Blaizzy/mlx-audio/tree/main/mlx_audio/tts/models)).
- No CosyVoice 4 exists: no HF match for "cosyvoice4," the newest FunAudioLLM TTS repo is still this one, and the CosyVoice repo's last commit is 2026-05-25 ([HF API, author=FunAudioLLM](https://huggingface.co/api/models?author=FunAudioLLM); [FunAudioLLM/CosyVoice commits](https://github.com/FunAudioLLM/CosyVoice/commits/main)).

### Not Qwen: "Qwen3.5-TTS" repos

- HF repos named `qwen3.5-TTS-*` or `Qwen3.5-0.8B-TTS-*` are community fine-tunes (for example, `vadimbelsky/qwen3.5-TTS-Emirati` is tagged `base_model:Qwen/Qwen3-TTS-12Hz-1.7B-Base`), not Qwen releases ([HF search](https://huggingface.co/api/models?search=Qwen3.5-TTS)).

## Streaming

- **The model supports it.** Qwen3-TTS uses a "Dual-Track hybrid streaming" architecture that can "output the first audio packet immediately after a single character is input," with end-to-end latency "as low as 97ms" ([README](https://github.com/QwenLM/Qwen3-TTS); [arXiv 2601.15621](https://arxiv.org/abs/2601.15621)).
- **Qwen's own `qwen-tts` package does not.** Its `non_streaming_mode` docstring says it "only simulates streaming text input ... rather than enabling true streaming input or streaming generation" ([qwen3_tts_model.py](https://github.com/QwenLM/Qwen3-TTS/blob/main/qwen_tts/inference/qwen3_tts_model.py)).
- vLLM-Omni was "offline inference" only at launch, with streaming promised later ([README, vLLM](https://github.com/QwenLM/Qwen3-TTS)).
- **mlx-audio does stream it.** "All generation methods support streaming via `stream=True`," with `streaming_interval` (default example 0.32 s, about 4 tokens at 12.5 Hz) setting chunk size ([mlx-audio qwen3_tts README](https://github.com/Blaizzy/mlx-audio/blob/main/mlx_audio/tts/models/qwen3_tts/README.md)).
- The CLI flag is `mlx_audio.tts.generate ... --stream`, with `--save` to also write the streamed audio to disk ([mlx-audio README](https://github.com/Blaizzy/mlx-audio)).
- Caveat: mlx-audio "prefills the complete input text before producing audio tokens," and "this also applies to Base voice cloning with or without a reference transcript," so audio output streams but text input does not ([mlx-audio qwen3_tts README](https://github.com/Blaizzy/mlx-audio/blob/main/mlx_audio/tts/models/qwen3_tts/README.md)).
- That means the 97 ms figure (first packet after one character of text) does not apply to mlx-audio; first-chunk time there is prefill plus one `streaming_interval` of tokens, which we should measure on the M5 Max.
- mlx-audio is current: v0.6.8 shipped 2026-11-23 ([releases](https://github.com/Blaizzy/mlx-audio/releases)).

## Best for zero-shot cloning of one speaker

- Within Qwen, `12Hz-1.7B-Base` is the right checkpoint: it is the only 1.7B cloner released and it beats 0.6B-Base and the unreleased 25Hz models on Qwen's own cloning WER and SIM ([README](https://github.com/QwenLM/Qwen3-TTS)).
- Pass a clean 3 s or longer reference with an exact `ref_text`, and avoid `x_vector_only_mode`, since the transcript-free mode is documented as lower quality ([README](https://github.com/QwenLM/Qwen3-TTS)).
- For a fixed single speaker, the officially recommended path to better fidelity than zero-shot is fine-tuning the Base model ("can be used for fine-tuning (FT) other models"), which community Base fine-tunes already do ([README](https://github.com/QwenLM/Qwen3-TTS); [vadimbelsky/qwen3.5-TTS-Emirati](https://huggingface.co/vadimbelsky/qwen3.5-TTS-Emirati)).

## Confidence

- High that no newer open-weight Qwen TTS exists: this comes straight from the HF API and the GitHub org listing, not from news.
- Medium on the Qwen-Audio-3.x dates and language counts, which come from search snippets; their hosted-only status is confirmed by the Alibaba Cloud doc.
- The cross-model quality comparisons are vendor self-reported; nobody has independently run a head-to-head on our speaker.

## Verdict

**Keep `Qwen3-TTS-12Hz-1.7B-Base`.**
It is still Qwen's newest open-weight TTS: nothing has shipped since 2026-01-22, the 25Hz models were never released, and Qwen-Audio-3.x is API-only.
Fun-CosyVoice3-0.5B is the only Alibaba alternative, and it is older, ties or loses on Qwen's English cloning numbers, and runs only on the `mlx-audio-plus` fork.
mlx-audio streams Qwen3-TTS audio output (`stream=True` / `--stream`), but only after a full text prefill, so measure first-chunk latency on the M5 Max rather than assuming 97 ms.

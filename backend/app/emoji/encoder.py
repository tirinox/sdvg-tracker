"""EmbeddingGemma 300M on onnxruntime: text → unit vector of 768 floats."""

from pathlib import Path

import numpy as np
import onnxruntime as ort
import sentencepiece as spm

# 4-bit weights (MatMulNBits): the int8 export keeps them as DequantizeLinear → MatMul and runs
# ~6x slower on CPU for the same answers.
MODEL_FILE = "model_q4.onnx"
TOKENIZER_FILE = "tokenizer.model"

# Gemma's sentencepiece ids are the model's ids: no shift, unlike XLM-R.
PAD, EOS, BOS = 0, 1, 2
# Titles and descriptions are short; a longer text is cut rather than refused.
MAX_TOKENS = 128

# onnxruntime reports usage to Microsoft over HTTP. Off: the server has no business calling out,
# and on macOS the exit flush of a pending report aborts the process (a destroyed mutex).
ort.disable_telemetry_events()


class Encoder:
    def __init__(self, model_dir: Path, threads: int = 1):
        # sentencepiece rather than the HF tokenizer.json: the same ids (checked on every
        # description) without parsing a 262k-token vocabulary from JSON.
        self.sp = spm.SentencePieceProcessor(model_file=str(model_dir / TOKENIZER_FILE))
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = threads
        opts.inter_op_num_threads = 1
        opts.enable_cpu_mem_arena = False
        self.session = ort.InferenceSession(
            str(model_dir / MODEL_FILE), opts, providers=["CPUExecutionProvider"]
        )

    def ids(self, text: str) -> list[int]:
        return [BOS, *self.sp.encode(text)[: MAX_TOKENS - 2], EOS]

    def encode(self, texts: list[str], batch: int = 32) -> np.ndarray:
        out = []
        for start in range(0, len(texts), batch):
            rows = [self.ids(t) for t in texts[start : start + batch]]
            ids = np.full((len(rows), max(map(len, rows))), PAD, dtype=np.int64)
            mask = np.zeros_like(ids)
            for r, row in enumerate(rows):
                ids[r, : len(row)] = row
                mask[r, : len(row)] = 1
            # The graph pools and projects itself (sentence-transformers' mean + dense layers).
            feed = {"input_ids": ids, "attention_mask": mask}
            vectors = self.session.run(["sentence_embedding"], feed)[0]
            out.append(vectors / np.linalg.norm(vectors, axis=1, keepdims=True))
        return np.concatenate(out).astype(np.float32)

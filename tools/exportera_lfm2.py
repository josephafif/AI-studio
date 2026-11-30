"""Gör om en LFM2- eller LFM3-modell (Liquid AI, t.ex. LFM2.5-350M, LFM3-1.7B) till Lennarts format:
.lmod + .tok.json + .lennart.

    python tools/exportera_lfm2.py <hf-mapp> <utmapp> [--id lfm2-5-350m] [--namn "LFM2.5 350M"] [--ctx 2048] [--float]

<hf-mapp> innehåller config.json, model.safetensors, tokenizer.json och LICENSE (som på Hugging Face).
Motorn (mobil/engine/lmengine.c) läser formatversion 2: korta faltningar och grupperad attention i blandade
lager, RMSNorm, SwiGLU och RoPE. Vikterna sparas som int8 med en skala per grupp om 64 vikter (kvantläge 2), utom normer och
faltningskärnor. En skala per rad (som Lennart 3) gav för stort fel för den här modellen (KL 0,011 mot 0,003).

Licens: LFM Open License v1.0. Den följer med i paketet (entry.licens_text) och som LICENS-LFM.txt, med en
notering om vad som är ändrat, så som licensen kräver (§4 a–b).
"""
import argparse
import json
import struct
import sys
from pathlib import Path

import torch
from safetensors import safe_open

sys.path.insert(0, str(Path(__file__).resolve().parent))
from exportera_mobil import Writer, _b64, _bytes_to_unicode, write_package  # noqa: E402

# Samma uppdelning som modellens förtokenisering, men utan (?i:…) som Dart och JavaScript inte kan.
LFM2_PATTERN = (r"'[sS]|'[tT]|'[rR][eE]|'[vV][eE]|'[mM]|'[lL][lL]|'[dD]|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}{1,3}"
                r"| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+")

ANDRINGAR = """Ändringar (enligt LFM Open License v1.0, §4 b):
Filen {id}.lmod är konverterad från {kalla} av AI Studio (Lennart-projektet):
vikterna är omsorterade till Lennarts .lmod-format och matriserna avrundade till int8 med en skala per 64 vikter.
Tokeniseraren är omskriven till Lennarts JSON-format.{tranad}
"""


class Vikter:
    """Läser vikterna en i taget ur safetensors (även uppdelade i flera filer), så att minnet räcker även för
    stora modeller på små maskiner."""

    def __init__(self, src: Path):
        idx = src / "model.safetensors.index.json"
        filer = sorted(set(json.loads(idx.read_text())["weight_map"].values())) if idx.exists() else ["model.safetensors"]
        self._var = {}
        for fn in filer:
            h = safe_open(str(src / fn), "pt")
            for k in h.keys():
                self._var[k] = h

    def __getitem__(self, k: str):
        return self._var[k].get_tensor(k)

    def form(self, k: str) -> list[int]:
        return list(self._var[k].get_slice(k).get_shape())

    def antal(self) -> int:
        n = 0
        for k in self._var:
            p = 1
            for x in self.form(k):
                p *= x
            n += p
        return n


# GGUF (llama.cpp) → Hugging Face-namn. Per lager: blk.<i>.<gguf> ↔ model.layers.<i>.<hf>.weight
GGUF_LAGER = {
    "operator_norm": "attn_norm", "ffn_norm": "ffn_norm", "post_operator_norm": "post_attention_norm", "post_ffn_norm": "post_ffw_norm",
    "self_attn.q_proj": "attn_q", "self_attn.k_proj": "attn_k", "self_attn.v_proj": "attn_v",
    "self_attn.o_proj": "attn_output", "self_attn.out_proj": "attn_output",
    "self_attn.q_norm": "attn_q_norm", "self_attn.k_norm": "attn_k_norm",
    "self_attn.q_layernorm": "attn_q_norm", "self_attn.k_layernorm": "attn_k_norm", "self_attn.gate_proj": "attn_gate",
    "conv.in_proj": "shortconv.in_proj", "conv.conv": "shortconv.conv", "conv.out_proj": "shortconv.out_proj",
    "feed_forward.w1": "ffn_gate", "feed_forward.w3": "ffn_up", "feed_forward.w2": "ffn_down",
}
GGUF_TOPP = {"model.embed_tokens.weight": "token_embd.weight", "model.embedding_norm.weight": "output_norm.weight"}


class GgufVikter:
    """Läser vikterna ur en GGUF-fil (llama.cpp) med samma gränssnitt som [Vikter]: kvantiserade matriser
    (Q8_0, Q6_K, Q4_K …) packas upp till float32 en i taget och får Hugging Face-namn och -form."""

    def __init__(self, fil: Path, lfm3: bool):
        import gguf  # pip install gguf

        self._gguf = gguf
        self._t = {t.name: t for t in gguf.GGUFReader(str(fil)).tensors}
        self._var = {}
        for hf, gn in GGUF_TOPP.items():
            if gn in self._t:
                self._var[hf] = gn
        i = 0
        while any(n.startswith(f"blk.{i}.") for n in self._t):
            for hf, gn in GGUF_LAGER.items():
                if f"blk.{i}.{gn}.weight" in self._t:
                    namn = hf
                    if gn in ("attn_output", "attn_q_norm", "attn_k_norm"):  # LFM2 och LFM3 har olika namn här
                        namn = {"attn_output": "self_attn.o_proj", "attn_q_norm": "self_attn.q_norm", "attn_k_norm": "self_attn.k_norm"}[gn] if lfm3 else \
                            {"attn_output": "self_attn.out_proj", "attn_q_norm": "self_attn.q_layernorm", "attn_k_norm": "self_attn.k_layernorm"}[gn]
                    self._var[f"model.layers.{i}.{namn}.weight"] = f"blk.{i}.{gn}.weight"
            i += 1
        okanda = set(self._t) - set(self._var.values()) - {"rope_freqs.weight"}
        if okanda:
            raise SystemExit(f"Okända vikter i GGUF-filen: {sorted(okanda)[:8]}")

    def __getitem__(self, k: str):
        import torch

        t = self._t[self._var[k]]
        a = self._gguf.quants.dequantize(t.data, t.tensor_type)
        return torch.from_numpy(a.astype("float32").reshape([int(x) for x in reversed(t.shape)]).copy())

    def form(self, k: str) -> list[int]:
        return [int(x) for x in reversed(self._t[self._var[k]].shape)]

    def antal(self) -> int:
        n = 0
        for k in self._var:
            p = 1
            for x in self.form(k):
                p *= x
            n += p
        return n

    def keys(self):
        return self._var.keys()


def dela_paket(paket: Path, delar: int) -> list[Path]:
    """Delar ett paket i [delar] lika stora bitar: <id>.del<k>av<n>.lennart (appen sätter ihop dem)."""
    storlek = paket.stat().st_size
    bit = -(-storlek // delar // 4096) * 4096
    stam = paket.name[: -len(".lennart")]
    ut = []
    with open(paket, "rb") as f:
        for k in range(1, delar + 1):
            p = paket.with_name(f"{stam}.del{k}av{delar}.lennart")
            with open(p, "wb") as o:
                kvar = min(bit, storlek - (k - 1) * bit)
                while kvar > 0:
                    b = f.read(min(kvar, 1 << 24))
                    o.write(b)
                    kvar -= len(b)
            ut.append(p)
    paket.unlink()
    return ut


def f32bits(x: float) -> int:
    return struct.unpack("<i", struct.pack("<f", x))[0]


def mat_grupp(w: Writer, t, gs: int = 64):
    """int8 med en skala per grupp om gs vikter (kvantläge 2): vikterna, sedan skalorna [rader][kolumner/gs]."""
    t = t.detach().float().cpu()
    r, c = t.shape
    assert c % gs == 0, (r, c)
    x = t.reshape(r, c // gs, gs)
    scale = x.abs().amax(dim=2).clamp(min=1e-12) / 127.0
    q = torch.round(x / scale[:, :, None]).clamp(-127, 127).to(torch.int8).reshape(r, c)
    w._pad()
    w.fh.write(q.numpy().tobytes())
    w.f32(scale.reshape(-1))


def lfm_tokenizer(tok: dict, vocab_size: int, tanker: bool = False) -> dict:
    vocab: dict[str, int] = tok["model"]["vocab"]
    if tok["model"].get("type") != "BPE":
        raise SystemExit("Tokeniseraren är inte BPE – stöds inte")
    # ignore_merges (t.ex. LFM2.5-2.6B): ett ord som finns i vokabulären blir en token direkt, utan sammanslagningar.
    hela_ord = bool(tok["model"].get("ignore_merges"))
    b2u = _bytes_to_unicode()
    u2b = {c: b for b, c in b2u.items()}
    added = {t["content"]: t for t in tok["added_tokens"]}
    tokens = [b""] * vocab_size
    for s, i in vocab.items():
        if s in added:
            # Specialtecken blir ingen text; andra tillagda (t.ex. <think>) skrivs som de är.
            tokens[i] = b"" if added[s]["special"] else s.encode("utf-8")
        else:
            tokens[i] = bytes(u2b[c] for c in s)
    merges = []
    for m in tok["model"]["merges"]:
        a, b = m.split(" ") if isinstance(m, str) else m
        merges.append([vocab[a], vocab[b], vocab[a + b]])
    sp = {t["content"]: t["id"] for t in tok["added_tokens"]}
    slut = sp["<|im_end|>"]
    ut = {
        "format": "lennart-tok-1",
        "pattern": LFM2_PATTERN,
        "byte_to_id": [vocab[b2u[b]] for b in range(256)],
        "merges": merges,
        "tokens": [_b64(t) for t in tokens],
        # ChatML: <|startoftext|><|im_start|>user\n…<|im_end|>\n<|im_start|>assistant\n
        "chat": "chatml",
        "hela_ord": hela_ord,
        "special": {"pad": sp["<|pad|>"], "bos": sp["<|startoftext|>"], "user": sp["<|im_start|>"],
                    "assistant": sp["<|im_start|>"], "end": slut},
        # Specialtecken som aldrig ska skrivas i ett svar.
        "banned": sorted(t["id"] for t in tok["added_tokens"] if t["special"] and t["id"] != slut),
    }
    if tanker:
        # Resonerande modell (t.ex. LFM2.5-2.6B): appen inleder svaret med <think> och visar resonemanget för sig.
        ut["tanke"] = [sp["<think>"], sp["</think>"]]
    return ut


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("src", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--id", default="lfm2-5-350m")
    ap.add_argument("--namn", default="LFM2.5 350M")
    ap.add_argument("--kalla", default="LiquidAI/LFM2.5-350M")
    ap.add_argument("--ctx", type=int, default=2048, help="kontext i appen (minne: KV- och faltningscache)")
    ap.add_argument("--float", action="store_true", help="float32 i stället för int8 (för kontroller)")
    ap.add_argument("--per-rad", action="store_true", help="int8 med en skala per rad (sämre; för jämförelser)")
    ap.add_argument("--beskrivning", default="Liquid AI:s LFM2.5-350M, konverterad men inte vidaretränad. Grunden för Lennart 4.0 – svenskan är svag än så länge.")
    ap.add_argument("--hue", type=int, default=28)
    ap.add_argument("--badge", default="LFM", help="texten i modellens ikon (högst 3–4 tecken)")
    ap.add_argument("--inget-paket", action="store_true")
    ap.add_argument("--tanker", action="store_true", help="resonerande modell: <think> … </think> före svaret")
    ap.add_argument("--bas", default=None, help="grundmodellen som källan i sin tur bygger på (t.ex. LiquidAI/LFM2.5-2.6B)")
    ap.add_argument("--max-tokens", type=int, default=300)
    ap.add_argument("--delar", type=int, default=1, help="dela paketet i så många filer (t.ex. för GitHubs gräns på 2 GiB per fil)")
    ap.add_argument("--gguf", type=Path, default=None,
                    help="läs vikterna ur en GGUF-fil (llama.cpp) i stället för safetensors; config.json, tokenizer.json och LICENSE tas från src")
    a = ap.parse_args()

    cfg = json.loads((a.src / "config.json").read_text())
    if cfg.get("model_type") not in ("lfm2", "lfm3"):
        raise SystemExit("Inte en LFM2- eller LFM3-modell")
    lfm3 = cfg["model_type"] == "lfm3"
    sd = GgufVikter(a.gguf, lfm3) if a.gguf else Vikter(a.src)
    d, layers, heads, kv = cfg["hidden_size"], cfg["num_hidden_layers"], cfg["num_attention_heads"], cfg["num_key_value_heads"]
    vocab, L = cfg["vocab_size"], cfg["conv_L_cache"]
    typer = cfg["layer_types"]
    ff = sd.form("model.layers.0.feed_forward.w1.weight")[0]
    rp = cfg.get("rope_parameters") or {}
    eps = cfg.get("norm_eps", 1e-5)
    hd = d // heads
    if lfm3:
        # LFM3: globala lager med partiell RoPE, glidlager (sliding_attention) med eget fönster och egen theta.
        assert cfg.get("head_dim", hd) == hd, "motorn förutsätter head_dim = hidden_size / heads"
        full, glid = rp["full_attention"], rp.get("sliding_attention", rp["full_attention"])
        assert full.get("rope_type", "default") == "default" and glid.get("rope_type", "default") == "default"
        theta = full["rope_theta"]
        par = lambda r: int(r.get("partial_rotary_factor", 1.0) * hd) // 2  # noqa: E731
        mask = sum(1 << i for i, t in enumerate(typer) if t in ("full_attention", "sliding_attention"))
        glidmask = sum(1 << i for i, t in enumerate(typer) if t == "sliding_attention")
        flaggor = 1 | (2 if cfg.get("use_sandwich_norm") else 0)
        utokat = [glidmask, cfg.get("sliding_window") or 0, f32bits(glid["rope_theta"]), par(full), par(glid), flaggor]
    else:
        theta = rp.get("rope_theta", cfg.get("rope_theta", 1e6))
        mask = sum(1 << i for i, t in enumerate(typer) if t == "full_attention")
        flaggor = 0
    assert cfg.get("tie_embedding", True), "Motorn förutsätter delade in- och utvikter"
    quant = not a.float
    lage = 0 if a.float else 1 if a.per_rad else 2  # kvantläge i huvudet
    a.out.mkdir(parents=True, exist_ok=True)
    w = Writer(a.out / f"{a.id}.lmod", [2, vocab, d, layers, heads, a.ctx, kv, ff, lage, 2 if lfm3 else 1, L, mask, f32bits(theta), f32bits(eps)])
    if lfm3:  # utökat huvud på 64 byte (se load_lfm i mobil/engine/lmengine.c)
        w.fh.write(struct.pack("<16i", *(utokat + [0] * (16 - len(utokat)))))
    g = lambda k: sd[k].float()  # noqa: E731
    mat = (lambda t: mat_grupp(w, t)) if lage == 2 else (lambda t: w.mat(t, quant))  # noqa: E731
    mat(g("model.embed_tokens.weight"))
    for i in range(layers):
        p = f"model.layers.{i}."
        w.f32(g(p + "operator_norm.weight"))
        w.f32(g(p + "ffn_norm.weight"))
        if flaggor & 2:
            w.f32(g(p + "post_operator_norm.weight"))
            w.f32(g(p + "post_ffn_norm.weight"))
        if lfm3 and typer[i] in ("full_attention", "sliding_attention"):
            for n in ["q_proj", "k_proj", "v_proj", "o_proj"]:
                mat(g(p + f"self_attn.{n}.weight"))
            w.f32(g(p + "self_attn.q_norm.weight"))
            w.f32(g(p + "self_attn.k_norm.weight"))
            w.f32(g(p + "self_attn.gate_proj.weight"))  # grind per huvud, behålls i float32 (liten)
        elif typer[i] == "full_attention":
            for n in ["q_proj", "k_proj", "v_proj", "out_proj"]:
                mat(g(p + f"self_attn.{n}.weight"))
            w.f32(g(p + "self_attn.q_layernorm.weight"))
            w.f32(g(p + "self_attn.k_layernorm.weight"))
        else:
            mat(g(p + "conv.in_proj.weight"))
            w.f32(g(p + "conv.conv.weight").reshape(d, L))
            mat(g(p + "conv.out_proj.weight"))
        for n in ["w1", "w3", "w2"]:
            mat(g(p + f"feed_forward.{n}.weight"))
    w.f32(g("model.embedding_norm.weight"))
    w.close()

    tok = lfm_tokenizer(json.loads((a.src / "tokenizer.json").read_text()), vocab, a.tanker)
    if lfm3 and a.tanker:
        tok["tom_tanke_i_historik"] = True  # mallen skriver tidigare svar som <think></think>svar
    (a.out / f"{a.id}.tok.json").write_text(json.dumps(tok), encoding="utf-8")
    licens = (a.src / "LICENSE").read_text(encoding="utf-8")
    # En vidaretränad modell har en egen notering (ANDRINGAR.txt från moln/lennart4/lfm_trana.py).
    egen = a.src / "ANDRINGAR.txt"
    tranad = ("\n" + egen.read_text(encoding="utf-8").strip()) if egen.exists() else " Inga vikter är tränade eller ändrade i övrigt."
    kalla = f"{a.kalla} (som bygger på {a.bas})" if a.bas else a.kalla
    andringar = ANDRINGAR.format(id=a.id, kalla=kalla, tranad=tranad)
    (a.out / "LICENS-LFM.txt").write_text(licens + "\n\n" + andringar, encoding="utf-8")
    params = sd.antal()
    entry = {
        "id": a.id, "name": a.namn, "description": a.beskrivning, "params": params, "steps": 0, "context": a.ctx, "vocab": vocab,
        "quant": ["float32", "int8", "int8-g64"][lage], "temperature": 0.3, "max_tokens": a.max_tokens, "top_k": 40, "hue": a.hue, "badge": a.badge,
        "arkitektur": cfg["model_type"], **({"tanker": True} if a.tanker else {}), "kalla": f"https://huggingface.co/{a.kalla}",
        **({"bas": f"https://huggingface.co/{a.bas}"} if a.bas else {}),
        "licens": "LFM Open License v1.0", "licens_text": licens, "andringar": andringar,
        # Appen kontrollerar storleken efter importen (fångar en saknad eller skadad del i ett delat paket).
        "lmod_storlek": (a.out / f"{a.id}.lmod").stat().st_size,
    }
    (a.out / f"{a.id}.modell.json").write_text(json.dumps(entry, ensure_ascii=False, indent=1), encoding="utf-8")
    if not a.inget_paket:
        paket = write_package(a.out, entry)
        if a.delar > 1:
            for p in dela_paket(paket, a.delar):
                print("del:", p, p.stat().st_size)
        else:
            print("paket:", paket)
    print(f"klart: {a.out / (a.id + '.lmod')} ({(a.out / (a.id + '.lmod')).stat().st_size / 1e6:.0f} MB), {params / 1e6:.1f} M parametrar")
    return 0


if __name__ == "__main__":
    sys.exit(main())

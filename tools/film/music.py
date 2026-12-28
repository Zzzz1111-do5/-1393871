"""配乐：ACE-Step 1.5 turbo（MIT）按段落生成纯器乐。分两步，内存省一半：
  venv/bin/python music.py gen <段名|all> [种子数=3] [起始种子=1]   -> mus/<段名>_s<种子>.npy（隐变量）
  venv_mus/bin/python music.py dec                                     -> 同名 .wav（48k 立体声）
模型权重按 bf16 放在内存里，算到哪一层才临时转成 float32（这台机器没有 bf16 指令，直接算会慢十倍）"""
import sys, os, time, glob, numpy as np
A = os.environ["FILM"]+"/audio"; M = A+"/models/ace"; O = A+"/mus"; os.makedirs(O, exist_ok=True)
CUE = {      # 名字: (描述, BPM, 调, 秒)
 "dawn": ("Cinematic film score, quiet desert at dawn before battle, low sustained strings drone, lonely solo cello melody, distant soft french horn, sparse felt piano notes, calm, noble, restrained, melancholic, spacious hall reverb, slow, orchestral, instrumental, no drums", 60, "D minor", 32),
 "fight": ("Hybrid orchestral war film score, relentless combat tension, driving low string ostinato, deep taiko drums, metallic percussion hits, dark low brass stabs, pulsing analog bass, aggressive, dark, suspenseful, urgent, powerful, wide cinematic mix, instrumental", 120, "D minor", 44),
 "hero": ("Epic heroic orchestral trailer music, reinforcements arrive, soaring french horns and trumpets theme, massive taiko drums, fast staccato strings, wordless choir swell, triumphant, emotional, powerful climax, big cinematic mix, instrumental", 120, "D minor", 36),
 "dusk": ("Emotional film score finale at sunset after battle, warm legato strings, gentle felt piano, solo cello melody, soft horn, relief, bittersweet, hopeful, tender, slow, ends on a long resolved final chord, orchestral, instrumental, no drums", 60, "D major", 30),
 # 第二部片子：不要英雄旋律，只要压着的低音和脉冲
 "wait2": ("Minimal dark war film underscore, deep sustained sub bass drone, slow bowed cello harmonics, distant metallic scrapes, very sparse low pulse, dread, cold, dry, restrained, no melody, no choir, no drums, instrumental", 60, "C minor", 48),
 "fight2": ("Minimal modern war film score, slow pounding distant timpani and distorted low brass descending glissando, relentless dread, dry ticking pulse, muted low string ostinato, industrial texture, realistic, cold, no heroic melody, no choir, instrumental", 90, "C minor", 48),
 "stalk2": ("Dark suspense underscore, quiet ticking pulse, low plucked double bass pattern, breathing sub bass swells, tense tremolo strings very soft, hunting, patient, minimal, dry, no melody, no choir, instrumental", 75, "C minor", 44),
 "after2": ("Desolate ambient aftermath score, single sustained string tone, faint felt piano notes far apart, soft low drone, wind-like texture, empty desert at dusk, unresolved, quiet, no drums, no melody, instrumental", 60, "C minor", 26),
}
def gen(names, n, s0):
    import torch, torch.nn.functional as F; from transformers import AutoTokenizer, AutoModel; torch.set_num_threads(int(os.environ.get("TH", "2"))); torch.set_grad_enabled(False)
    tk = AutoTokenizer.from_pretrained(M+"/Qwen3-Embedding-0.6B"); te = AutoModel.from_pretrained(M+"/Qwen3-Embedding-0.6B", dtype=torch.float32).eval(); C = {}
    for k in names:
        cap, bpm, key, sec = CUE[k]; txt = f"# Instruction\nFill the audio semantic mask based on the given conditions:\n\n# Caption\n{cap}\n\n# Metas\n- bpm: {bpm}\n- timesignature: 4\n- keyscale: {key}\n- duration: {sec} seconds\n<|endoftext|>\n"; ly = "# Languages\nunknown\n\n# Lyric\n[Instrumental]<|endoftext|>"
        a = tk([txt], return_tensors="pt", truncation=True, max_length=256); b = tk([ly], return_tensors="pt", truncation=True, max_length=2048); C[k] = (te(input_ids=a.input_ids).last_hidden_state, a.attention_mask.bool(), te.get_input_embeddings()(b.input_ids), b.attention_mask.bool())
    del te; t = time.time(); m = AutoModel.from_pretrained(M+"/acestep-v15-turbo", trust_remote_code=True, dtype=torch.bfloat16, low_cpu_mem_usage=True).eval()
    big = 0
    for q in m.modules():
        if isinstance(q, torch.nn.Linear) and q.weight.numel() > 2e5: big += q.weight.numel(); q.forward = (lambda x, q=q: F.linear(x, q.weight.float(), None if q.bias is None else q.bias.float()))
        else:
            for p in q.parameters(recurse=False): p.data = p.data.float()
            for nme, bf in q.named_buffers(recurse=False):
                if bf.is_floating_point(): bf.data = bf.data.float()
    sil = torch.load(M+"/acestep-v15-turbo/silence_latent.pt", map_location="cpu", weights_only=True).float(); sil = sil.transpose(1, 2) if sil.shape[1] == 64 else sil; print("载入", round(time.time()-t, 1), "大矩阵", big/1e9, "静音隐变量", tuple(sil.shape), flush=True)
    for s in range(s0, s0+n):
        for k in names:
            f = f"{O}/{k}_s{s}.npy"
            if os.path.exists(f): continue
            t = time.time(); L = CUE[k][3]*25; h, hm, l, lm = C[k]; r = m.generate_audio(text_hidden_states=h, text_attention_mask=hm, lyric_hidden_states=l, lyric_attention_mask=lm, refer_audio_acoustic_hidden_states_packed=sil[:, :750], refer_audio_order_mask=torch.zeros(1, dtype=torch.long), src_latents=sil[:, :L], chunk_masks=torch.ones(1, L, 64), is_covers=torch.zeros(1), silence_latent=sil, seed=s, shift=3.0)
            np.save(f, r["target_latents"][0].float().numpy()); print(k, s, round(time.time()-t, 1), "秒", flush=True)
def dec():
    import torch, soundfile as sf; from diffusers import AutoencoderOobleck; torch.set_num_threads(int(os.environ.get("TH", "2"))); torch.set_grad_enabled(False); v = AutoencoderOobleck.from_pretrained(M+"/vae").eval()
    for f in sorted(glob.glob(O+"/*.npy")):
        w = f[:-4]+".wav"
        if os.path.exists(w): continue
        t = time.time(); z = torch.tensor(np.load(f)).T[None]; N = z.shape[-1]; H = 1920; st = 200; ov = 24; y = np.zeros((2, N*H), np.float32)
        for a in range(0, N, st): p, q = max(0, a-ov), min(N, a+st+ov); u = v.decode(z[..., p:q]).sample[0].numpy(); b = min(N, a+st); y[:, a*H:b*H] = u[:, (a-p)*H:(a-p)*H+(b-a)*H]
        sf.write(w, y.T, 48000, subtype="FLOAT"); print(os.path.basename(w), "峰", round(float(np.abs(y).max()), 2), round(time.time()-t, 1), "秒", flush=True)
if __name__ == "__main__":
    if sys.argv[1] == "gen": gen(list(CUE) if sys.argv[2] == "all" else sys.argv[2].split(","), int((sys.argv+["", "3"])[3] or 3) if len(sys.argv) > 3 else 3, int(sys.argv[4]) if len(sys.argv) > 4 else 1)
    else: dec()

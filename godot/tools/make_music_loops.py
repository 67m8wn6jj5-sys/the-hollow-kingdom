"""Prepare short loops from licensed full performances, preserving pitch and tempo."""
from pathlib import Path
import subprocess
import numpy as np

ROOT = Path(__file__).resolve().parents[1] / "music"
RATE = 44100
ANALYSIS_RATE = RATE // 2
HOP = 441  # 20 ms at 22050 Hz
NFFT = 4096
FADE = int(.045 * RATE)
# Opening thematic sections, before later contrasting material.
TRACKS = {"bach_c_minor": (0.5, 8.0),
          "chopin_fantaisie": (4.0, 15.0),
          "chopin_revolutionary": (0.5, 10.0)}

def decode(path):
    b = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", str(path),
                                 "-f", "f32le", "-ac", "2", "-ar", str(RATE), "-"])
    return np.frombuffer(b, dtype="<f4").reshape(-1, 2)

def features(stereo):
    x = stereo[:RATE*70].mean(axis=1)[::2]
    padded = np.pad(x, (NFFT//2, NFFT//2))
    frames = np.lib.stride_tricks.sliding_window_view(padded, NFFT)[::HOP]
    window = np.hanning(NFFT)
    freq = np.fft.rfftfreq(NFFT, 1/ANALYSIS_RATE)
    good = (freq >= 82) & (freq <= 3500)
    midi = np.rint(69 + 12*np.log2(freq[good]/440)).astype(int)
    bank = np.eye(12)[midi % 12]
    spec = np.abs(np.fft.rfft(frames*window, axis=1))[:, good]
    # Harmonic chroma and positive spectral flux retain both pitch and attacks.
    chroma = np.sqrt(spec) @ bank
    chroma /= np.linalg.norm(chroma, axis=1, keepdims=True) + 1e-8
    log_spec = np.log1p(spec)
    flux = np.maximum(0, np.diff(log_spec, axis=0, prepend=log_spec[:1])).mean(axis=1)
    flux /= max(np.percentile(flux, 95), 1e-8)
    rms = np.sqrt(np.mean(frames**2, axis=1))
    rms /= max(np.percentile(rms, 95), 1e-8)
    return chroma, flux, rms

def choose(stereo, start_range):
    c, f, rms = features(stereo)
    # Candidate seams lie just before a note attack, to avoid cutting a transient.
    peaks = np.where((f[1:-1] >= f[:-2]) & (f[1:-1] >= f[2:]) &
                     (f[1:-1] > .35))[0]+1
    points = np.unique(np.maximum(0, peaks-2))
    # Aggregate harmony and rhythm in both directions around the splice.
    offsets = np.array([-30,-20,-10,-5,0,5,10,20,30])
    points = points[(points > 35) & (points < len(f)-35)]
    starts = points[(points >= round(start_range[0]*50)) &
                    (points <= round(start_range[1]*50))]
    ends = points[points < min(len(f)-35, 65*50)]
    if not len(starts):
        starts = np.arange(max(36,round(start_range[0]*50)),
                           round(start_range[1]*50), 5)
    if not len(ends):
        ends = np.arange(1000,min(len(f)-35,65*50),5)
    best = None
    for a in starts:
        b = ends[(ends-a >= 1000) & (ends-a <= 2250)]
        if not len(b): continue
        ca = c[a+offsets]
        cb = c[b[:,None]+offsets]
        harmonic = np.mean(np.sum(ca[None,:,:]*cb, axis=-1),axis=1)
        rhythm = np.mean(np.abs(f[b[:,None]+offsets]-f[a+offsets]),axis=1)
        level = np.mean(np.abs(rms[b[:,None]+offsets]-rms[a+offsets]),axis=1)
        quiet = rms[a-1]+rms[b-1]
        # Prefer comparable harmonic/rhythmic context and low-energy splice;
        # modest preference for longer phrases (less repetitive).
        score = harmonic - .12*rhythm - .15*level - .045*quiet + .025*(b-a-1000)/1250
        j = int(np.argmax(score))
        if best is None or score[j] > best[0]:
            best = (float(score[j]), int(a), int(b[j]))
    if best is None: raise RuntimeError("No viable phrase-length seam")
    score,a,b = best
    # Refine each boundary to the lowest RMS in a short neighborhood.
    def refine(i):
        center = i*HOP*2
        candidates = np.arange(center-441,center+442,44)
        energy = [np.mean(stereo[q-220:q+220]**2) for q in candidates]
        return int(candidates[int(np.argmin(energy))])
    return refine(a),refine(b),score

def prepare(name, bounds):
    path = ROOT / (name+".ogg")
    stereo = decode(path)
    a,b,score = choose(stereo,bounds)
    out = stereo[a:b].copy()
    # Blend the end into the actual audio immediately preceding the start.
    # This preserves the first downbeat and creates a continuous boundary.
    t = np.linspace(0,1,FADE,dtype=np.float32)
    blend = (.5-.5*np.cos(np.pi*t))[:,None]
    out[-FADE:] = out[-FADE:]*(1-blend) + stereo[a-FADE:a]*blend
    duration = len(out)/RATE
    if not 19.5 <= duration <= 45.5: raise RuntimeError("Loop length out of range")
    # Vorbis may alter boundary samples, even when the source seam is
    # continuous. Keep the musical crossfade and apply a microscopic
    # raised-cosine edge taper before compression; verify decoded audio.
    temp = path.with_name(name+".loop.ogg")
    for edge_ms in (4, 8, 12, 20):
        edited = out.copy()
        edge = int(edge_ms * RATE / 1000)
        ramp = (.5-.5*np.cos(np.linspace(0,np.pi,edge,dtype=np.float32)))[:,None]
        edited[:edge] *= ramp
        edited[-edge:] *= ramp[::-1]
        subprocess.run(["ffmpeg","-nostdin","-v","error","-y","-f","f32le",
                        "-ar",str(RATE),"-ac","2","-i","-","-c:a","libvorbis",
                        "-q:a","5",str(temp)],input=edited.astype("<f4").tobytes(),check=True)
        check = decode(temp)
        if abs(len(check)-len(out)) > RATE*.03:
            raise RuntimeError("Encoded duration mismatch")
        discontinuity = float(np.max(np.abs(check[-1]-check[0])))
        if discontinuity <= .03:
            break
        print(f"{name}: retrying edge taper; decoded seam delta {discontinuity:.5f}",flush=True)
    else:
        raise RuntimeError(f"{name}: decoded seam exceeds tolerance ({discontinuity:.5f})")
    temp.replace(path)
    report = f"{name}: source {a/RATE:.3f}s to {b/RATE:.3f}s; {duration:.3f}s loop; match score {score:.3f}; 45 ms boundary blend, {edge_ms} ms edge taper; decoded seam delta {discontinuity:.5f}."
    print(report)
    return report

reports = [prepare(name,bounds) for name,bounds in TRACKS.items()]
with (ROOT/"SOURCES.txt").open("a",encoding="utf-8") as f:
    f.write("\nPIANO_LOOPS_V1\n")
    f.write("Loop edits supersede full-performance playback. Opening-theme excerpts selected by harmonic/rhythmic recurrence analysis, retaining original tempo and pitch. Stage-specific looping; subjective musical seam quality requires listening.\n")
    f.write("\n".join(reports)+"\n")

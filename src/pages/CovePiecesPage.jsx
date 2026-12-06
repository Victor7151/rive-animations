import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Box, Puzzle, Volume2, Layers, Save, ShieldAlert, Copy, Check, RotateCcw, Star,
} from 'lucide-react';

/*
 * Cove Pieces — a picture-block puzzle game made in Rive.
 *
 * Twelve Blender renders of a toon lighthouse cove are cut into polyomino
 * pieces by one Luau script (cove-pieces/board.luau), which also runs the
 * home, level select and settings screens, the timer, stars and sound.
 * The script only talks through the `Puzzle` view model.
 *
 * A .riv keeps nothing between visits, so this page is the save system: it
 * stores `progress` ("3,2,0,...", best stars per level) and the settings
 * `sfxOn` / `ambOn` / `timerOn` in localStorage and writes them back on load.
 *
 * Needs a signed build (`npm run cove:publish`).
 */
const RIV_URL = '/cove-pieces.riv';
const SAVE_KEY = 'cove-pieces-save-v1';
const LEVELS = 12;
const EMPTY = Array(LEVELS).fill(0).join(',');

const PIPELINE = [
  { icon: Box, label: 'Blender', title: '12 toon renders', body: 'One headless script lights a modelled lighthouse cove in cel shading with ink outlines, then shoots morning, storm, night and sunset moods at 200 px per puzzle cell.' },
  { icon: Puzzle, label: 'Luau', title: 'Pieces cut by clipping', body: 'Letter maps become polyomino pieces. Each is a clip path over the picture, dragged on a grid and snapped home. No guide image: a limited Peek instead.' },
  { icon: Layers, label: 'Screens', title: 'Home, levels, settings', body: 'Layered screens fade and rise over the game. Twelve cards show best stars and unlock in order. Settings switch sounds and a relaxed, timer-free mode.' },
  { icon: Volume2, label: 'Audio', title: 'Sounds made in code', body: 'Every effect is synthesised: pops, wooden taps, bells, chimes. The ocean bed loops seamlessly by scheduling each pass on the audio clock.' },
  { icon: Save, label: 'Host', title: 'The page keeps the save', body: 'Stars and settings live in the view model. The host stores them and writes them back on load; a Unity game would do the same.' },
];

const UNITY_SNIPPET = `using Rive;
using UnityEngine;

public class CovePiecesSave : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("Puzzle");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);

        // Restore the save: best stars per level and the settings.
        _vmi.GetStringProperty("progress").Value =
            PlayerPrefs.GetString("progress", "0,0,0,0,0,0,0,0,0,0,0,0");
        _vmi.GetNumberProperty("sfxOn").Value = PlayerPrefs.GetFloat("sfxOn", 1);
        _vmi.GetNumberProperty("timerOn").Value = PlayerPrefs.GetFloat("timerOn", 1);
    }

    // Call when the "solved" trigger fires (or on pause / quit).
    public void Save()
    {
        PlayerPrefs.SetString("progress", _vmi.GetStringProperty("progress").Value);
        PlayerPrefs.SetFloat("sfxOn", _vmi.GetNumberProperty("sfxOn").Value);
        PlayerPrefs.SetFloat("timerOn", _vmi.GetNumberProperty("timerOn").Value);
        PlayerPrefs.Save();
    }
}`;

function readSave() {
  try {
    return JSON.parse(localStorage.getItem(SAVE_KEY) || 'null');
  } catch {
    return null;
  }
}

function totalStars(progress) {
  return String(progress || '')
    .split(',')
    .reduce((n, v) => n + (parseInt(v, 10) || 0), 0);
}

function useCopy(text) {
  const [copied, setCopied] = useState(false);
  const copy = useCallback(() => {
    navigator.clipboard?.writeText(text).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    });
  }, [text]);
  return [copied, copy];
}

export default function CovePiecesPage() {
  const canvasRef = useRef(null);
  const vmiRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');
  const [stars, setStars] = useState(() => totalStars(readSave()?.progress));
  const [log, setLog] = useState([]);
  const [copied, copy] = useCopy(UNITY_SNIPPET);

  const pushLog = useCallback((text, tone) => {
    const time = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    setLog((l) => [{ id: Math.random(), time, text, tone }, ...l].slice(0, 6));
  }, []);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return undefined;

    RuntimeLoader.setWasmUrl('/rive.wasm');
    RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
    RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

    const subs = [];
    const rive = new Rive({
      src: RIV_URL,
      canvas,
      artboard: 'Cove Pieces',
      stateMachine: 'Puzzle',
      autoplay: true,
      autoBind: false,
      // A canvas handed to the replay worker can never be reused, which breaks
      // React's double mount in dev.
      useReplayWorker: false,
      layout: new Layout({ fit: Fit.Contain, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Puzzle');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Puzzle view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);
        vmiRef.current = vmi;

        // Restore the save before the first frame reads it.
        const saved = readSave();
        if (saved) {
          if (typeof saved.progress === 'string' && vmi.string('progress')) vmi.string('progress').value = saved.progress;
          ['sfxOn', 'ambOn', 'timerOn'].forEach((k) => {
            if (typeof saved[k] === 'number' && vmi.number(k)) vmi.number(k).value = saved[k];
          });
        }

        const persist = () => {
          const data = {
            progress: vmi.string('progress')?.value ?? EMPTY,
            sfxOn: vmi.number('sfxOn')?.value ?? 1,
            ambOn: vmi.number('ambOn')?.value ?? 1,
            timerOn: vmi.number('timerOn')?.value ?? 1,
          };
          try {
            localStorage.setItem(SAVE_KEY, JSON.stringify(data));
          } catch {
            /* private mode: play on without saving */
          }
          setStars(totalStars(data.progress));
        };
        const listen = (prop, fn) => {
          if (!prop) return;
          prop.on(fn);
          subs.push(prop);
        };
        listen(vmi.string('progress'), persist);
        ['sfxOn', 'ambOn', 'timerOn'].forEach((k) =>
          listen(vmi.number(k), () => {
            persist();
            pushLog(`${k} = ${vmi.number(k)?.value}`, 'set');
          }));
        listen(vmi.trigger('solved'), () => {
          const n = vmi.number('stars')?.value ?? 0;
          pushLog(`solved  →  ${vmi.string('levelName')?.value ?? ''}, ${n} star${n === 1 ? '' : 's'}`, 'ok');
        });
        listen(vmi.trigger('timeUp'), () => pushLog(`timeUp  →  ${vmi.string('levelName')?.value ?? ''}`, 'bad'));
        persist();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load Cove Pieces. Build a signed file with "npm run cove:publish" ' +
            '(web runtimes reject unsigned scripts). ' + (typeof err === 'string' ? err : '')
        );
      },
    });

    const onResize = () => rive.resizeDrawingSurfaceToCanvas();
    window.addEventListener('resize', onResize);
    return () => {
      window.removeEventListener('resize', onResize);
      subs.forEach((p) => p.off());
      vmiRef.current = null;
      rive.cleanup();
    };
  }, [pushLog]);

  const clearSave = useCallback(() => {
    const vmi = vmiRef.current;
    if (vmi?.string('progress')) vmi.string('progress').value = EMPTY;
    pushLog('host cleared the save', 'host');
  }, [pushLog]);

  const ready = status === 'ready';

  return (
    <div className="min-h-screen bg-[#0D2236] text-[#FFF8EA]">
      <header className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8 pt-10 pb-6">
        <p className="text-[11px] font-mono uppercase tracking-[0.25em] text-[#FFC93C]/80">
          Rive · Puzzle Game · Blender art · Unity-ready
        </p>
        <h1 className="mt-3 text-3xl sm:text-4xl font-semibold tracking-tight">Cove Pieces</h1>
        <p className="mt-3 max-w-2xl text-sm sm:text-base text-white/65 leading-relaxed">
          A seaside picture puzzle built entirely in Rive. Twelve lighthouse scenes rendered in Blender are cut into
          block pieces; drag them into the frame to rebuild the picture. There is no faint guide underneath, only a
          Peek that shows the picture for a moment, and three stars go to players who solve it from memory.
        </p>
      </header>

      <main className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8 pb-16">
        <section className="grid gap-6 lg:grid-cols-[minmax(0,460px)_1fr] items-start">
          <div className="rounded-3xl border border-white/10 bg-[#CBE4E1] shadow-[0_30px_100px_rgba(0,0,0,0.55)] overflow-hidden">
            {/* min-w-0: a canvas's pixel width must never size its container. */}
            <div className="relative w-full min-w-0 aspect-[9/16] max-h-[85vh] mx-auto">
              <canvas
                ref={canvasRef}
                aria-label="Cove Pieces puzzle game. Tap Play, then drag the pieces into the frame."
                className="w-full h-full block outline-none touch-none"
              />
              {status === 'loading' && (
                <div className="absolute inset-0 flex flex-col items-center justify-center bg-[#0D2236]" role="status">
                  <div className="w-9 h-9 border-2 border-white/20 border-t-[#FFC93C] rounded-full animate-spin mb-3" />
                  <p className="text-xs font-mono uppercase tracking-widest text-white/60">Rolling in the tide…</p>
                </div>
              )}
              {status === 'error' && (
                <div className="absolute inset-0 flex flex-col items-center justify-center p-6 text-center bg-[#0D2236]" role="alert">
                  <ShieldAlert className="w-8 h-8 text-rose-400 mb-2" />
                  <p className="text-sm font-semibold text-white mb-1">Runtime Error</p>
                  <p className="text-xs text-white/55 font-mono max-w-md">{message}</p>
                </div>
              )}
            </div>
          </div>

          <div className="space-y-6">
            <div className="p-5 sm:p-6 rounded-2xl bg-white/[0.04] border border-white/10">
              <p className="flex items-center gap-2 text-[10px] font-mono uppercase tracking-wider text-white/45">
                <Save className="w-3.5 h-3.5" /> Act as the game: the save
              </p>
              <div className="mt-3 flex items-center gap-3">
                <Star className="w-6 h-6 text-[#FFC93C]" fill="#FFC93C" />
                <span className="text-2xl font-semibold">{stars}</span>
                <span className="text-sm text-white/50">/ {LEVELS * 3} stars saved in this browser</span>
              </div>
              <p className="mt-3 text-xs text-white/55 leading-relaxed">
                The file writes <code className="text-[#FFC93C]/90">progress</code> and the settings to its view model;
                this page stores them and hands them back next visit. Reload the page and your stars are still here.
              </p>
              <button type="button" disabled={!ready} onClick={clearSave}
                className="mt-4 px-4 py-2.5 rounded-xl text-xs font-semibold uppercase tracking-wider flex items-center gap-2 border border-[#E8603C]/50 text-[#FFB59E] bg-[#E8603C]/[0.08] transition active:scale-95 disabled:opacity-40">
                <RotateCcw className="w-4 h-4" /> Clear save
              </button>
            </div>

            <div className="p-5 sm:p-6 rounded-2xl bg-white/[0.04] border border-white/10">
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/45">Events from the file</p>
              <ul className="mt-3 space-y-1.5 font-mono text-[11px] min-h-[104px]" aria-live="polite">
                {log.length === 0 && <li className="text-white/35">Solve a picture, run out of time or change a setting to see events arrive here.</li>}
                {log.map((e) => (
                  <li key={e.id} className="flex gap-3">
                    <span className="text-white/30">{e.time}</span>
                    <span style={{ color: e.tone === 'ok' ? '#4ADE80' : e.tone === 'bad' ? '#FB7185' : e.tone === 'set' ? '#FCD34D' : '#67E8F9' }}>{e.text}</span>
                  </li>
                ))}
              </ul>
            </div>

            <p className="text-xs text-white/45 leading-relaxed">
              Tap PLAY to start; sound begins with that first tap. Drag pieces anywhere on the board and drop them in the
              frame. The eye button peeks, the arrow restarts. Turn the timer off in Settings for relaxed play.
            </p>
          </div>
        </section>

        <section className="mt-14">
          <div className="flex items-center justify-between gap-4">
            <h2 className="text-xl font-semibold tracking-tight">Drop it into Unity</h2>
            <button type="button" onClick={copy}
              className="flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-white/5 hover:bg-white/10 border border-white/10 text-xs text-white/80 transition">
              {copied ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
              {copied ? 'Copied' : 'Copy'}
            </button>
          </div>
          <p className="mt-2 max-w-2xl text-sm text-white/55">
            The whole game runs inside the file; the host only keeps the save. Outputs:{' '}
            <code className="text-[#FFC93C]/90">solved</code> with <code className="text-[#FFC93C]/90">stars</code>,{' '}
            <code className="text-[#FFC93C]/90">timeUp</code>, and <code className="text-[#FFC93C]/90">progress</code>.
            Inputs: <code className="text-[#FFC93C]/90">progress</code>, <code className="text-[#FFC93C]/90">sfxOn</code>,{' '}
            <code className="text-[#FFC93C]/90">ambOn</code>, <code className="text-[#FFC93C]/90">timerOn</code>.
          </p>
          <pre className="mt-4 p-5 rounded-2xl bg-[#0A1B2B] border border-white/10 overflow-x-auto text-[12px] leading-relaxed text-white/75 font-mono">
            <code>{UNITY_SNIPPET}</code>
          </pre>
        </section>

        <section className="mt-14">
          <h2 className="text-xl font-semibold tracking-tight">How it was built</h2>
          <ol className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
            {PIPELINE.map(({ icon: Icon, label, title, body }, i) => (
              <li key={label} className="p-5 rounded-2xl bg-white/[0.04] border border-white/10">
                <div className="flex items-center gap-2 text-[#FFC93C]/85">
                  <span className="text-[10px] font-mono">{String(i + 1).padStart(2, '0')}</span>
                  <Icon className="w-4 h-4" />
                  <span className="text-[10px] font-mono uppercase tracking-wider">{label}</span>
                </div>
                <p className="mt-3 text-sm font-medium text-white">{title}</p>
                <p className="mt-1.5 text-xs leading-relaxed text-white/55">{body}</p>
              </li>
            ))}
          </ol>
          <p className="mt-8 text-xs text-white/40 leading-relaxed">
            Font: Fredoka (SIL Open Font License). Pictures rendered in Blender and sounds synthesised for this piece.
          </p>
        </section>
      </main>
    </div>
  );
}

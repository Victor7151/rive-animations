import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Box, Cpu, Crosshair, Target, Workflow, ShieldAlert, Copy, Check, Gamepad2, Star, RotateCcw,
} from 'lucide-react';

/*
 * Range 7 — an indoor shooting range trainer made in Rive.
 *
 * A Blender warehouse (range7/tools/build_range.py -> models/range.glb) and a
 * Mixamo X Bot holding the Armory KV-7 (models/soldier.glb, kept out of the
 * repo) are parsed by Luau and drawn in a GPU Canvas with a WGSL shader, over
 * the shoulder. The script runs six drills and writes the `Range` view model.
 *   in:  difficulty (0..2), sight, barrel, mag, stock (0..2), skin (0..3),
 *        sfxOn, progress ("3,2,0,0,0,0", best stars per drill)
 *   out: screen, stars1..6, lock1..6, starsTotal, resTitle, resScore,
 *        resStars, drillComplete (trigger)
 *
 * The page saves `progress` and the settings in localStorage.
 * Needs a signed build (`npm run range7:publish`) and `enableGPUCanvas`.
 */
const RIV_URL = '/range7.riv';
const SAVE_KEY = 'range7.save.v1';
const EMPTY = '0,0,0,0,0,0';
const DIFFS = ['Recruit', 'Regular', 'Veteran'];
const SIGHTS = ['Iron Sights', 'Reflex', '6x Scope'];

const PIPELINE = [
  { icon: Box, label: 'Blender', title: 'A warehouse range', body: 'A headless Blender script builds the range: booths, lanes, paper targets, steel plates, pop-ups and rails, with named materials, in one .glb.' },
  { icon: Cpu, label: 'Mixamo', title: 'A shooter on the line', body: 'A Mixamo character gets idle, aim, fire and reload clips and the Armory rifle fitted to its palms. Luau skins it on the GPU.' },
  { icon: Crosshair, label: 'Ballistics', title: 'Every shot is a ray', body: 'Shots are cast from the camera through the crosshair. Sway, recoil, breath control and the optic change where they land.' },
  { icon: Target, label: 'Drills', title: 'Six ways to train', body: 'Fundamentals, recoil control, reaction, tracking, precision and judgement, each at three difficulties. Stars unlock the next drill.' },
  { icon: Workflow, label: 'View model', title: 'The game owns the save', body: 'Stars, settings and the loadout live in the Range view model, so a game can restore them and hear when a drill is done.' },
];

const UNITY_SNIPPET = `using Rive;
using UnityEngine;

public class ShootingRange : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("Range");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);

        // Restore stars per drill and the player's settings.
        _vmi.GetStringProperty("progress").Value =
            PlayerPrefs.GetString("range.progress", "0,0,0,0,0,0");
        _vmi.GetNumberProperty("difficulty").Value = PlayerPrefs.GetInt("range.difficulty", 1);
        _vmi.GetNumberProperty("sight").Value = PlayerPrefs.GetInt("range.sight", 2);

        // Bring the loadout from the Armory screen.
        var kit = PlayerLoadout.Load();
        _vmi.GetNumberProperty("barrel").Value = kit.Barrel;
        _vmi.GetNumberProperty("mag").Value = kit.Mag;
        _vmi.GetNumberProperty("stock").Value = kit.Stock;
        _vmi.GetNumberProperty("skin").Value = kit.Skin;
    }

    // Wire this to the "drillComplete" trigger with your Rive Unity version's API.
    void OnDrillComplete()
    {
        PlayerPrefs.SetString("range.progress", _vmi.GetStringProperty("progress").Value);
        PlayerPrefs.Save();
        int stars = (int)_vmi.GetNumberProperty("resStars").Value; // 0..3
        Achievements.Report("range-drill", stars);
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

export default function Range7Page() {
  const canvasRef = useRef(null);
  const vmiRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');
  const [stars, setStars] = useState(() => totalStars(readSave()?.progress));
  const [settings, setSettings] = useState({ difficulty: 1, sight: 2, screen: 0 });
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
      artboard: 'Range 7',
      stateMachine: 'Range',
      autoplay: true,
      autoBind: false,
      enableGPUCanvas: true,
      // A canvas handed to the replay worker can never be reused, which breaks
      // React's double mount in dev.
      useReplayWorker: false,
      // The 16:9 range is shown whole on every screen size.
      layout: new Layout({ fit: Fit.Contain, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Range');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Range view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);
        vmiRef.current = vmi;

        // Restore the save before the first frame reads it.
        const saved = readSave();
        if (saved) {
          if (typeof saved.progress === 'string' && vmi.string('progress')) vmi.string('progress').value = saved.progress;
          ['difficulty', 'sight', 'sfxOn'].forEach((k) => {
            if (typeof saved[k] === 'number' && vmi.number(k)) vmi.number(k).value = saved[k];
          });
        }

        const n = (k, d) => vmi.number(k)?.value ?? d;
        const refresh = () => setSettings({ difficulty: Math.round(n('difficulty', 1)), sight: Math.round(n('sight', 2)), screen: Math.round(n('screen', 0)) });
        const persist = () => {
          const data = {
            progress: vmi.string('progress')?.value ?? EMPTY,
            difficulty: n('difficulty', 1),
            sight: n('sight', 2),
            sfxOn: n('sfxOn', 1),
          };
          try {
            localStorage.setItem(SAVE_KEY, JSON.stringify(data));
          } catch {
            /* private mode: train on without saving */
          }
          setStars(totalStars(data.progress));
        };
        const listen = (prop, fn) => {
          if (!prop) return;
          prop.on(fn);
          subs.push(prop);
        };
        listen(vmi.string('progress'), persist);
        ['difficulty', 'sight', 'sfxOn'].forEach((k) => listen(vmi.number(k), () => { persist(); refresh(); }));
        listen(vmi.number('screen'), refresh);
        listen(vmi.trigger('drillComplete'), () => {
          const title = vmi.string('resTitle')?.value ?? 'Drill';
          const score = vmi.string('resScore')?.value ?? '';
          const s = Math.round(n('resStars', 0));
          pushLog(`drillComplete  →  ${title} · ${score} · ${'★'.repeat(s)}${'☆'.repeat(3 - s)}`, 'ok');
        });
        refresh();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load Range 7. Build a signed file with "npm run range7:publish" ' +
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

  const write = useCallback((key, value, label) => {
    const p = vmiRef.current?.number(key);
    if (!p) return;
    p.value = value;
    pushLog(`host set ${key} = ${value} (${label})`, 'host');
  }, [pushLog]);

  const resetProgress = useCallback(() => {
    const p = vmiRef.current?.string('progress');
    if (!p) return;
    p.value = EMPTY;
    // The drill cards read progress when the range starts; reload to apply it.
    try {
      localStorage.setItem(SAVE_KEY, JSON.stringify({ ...(readSave() || {}), progress: EMPTY }));
    } catch {
      /* ignore */
    }
    window.location.reload();
  }, []);

  const ready = status === 'ready';
  const onMenu = settings.screen === 0;

  return (
    <div className="min-h-screen bg-[#07090B] text-[#E8EDF2]">
      <header className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-10 pb-6">
        <p className="text-[11px] font-mono uppercase tracking-[0.25em] text-amber-400/80">
          Rive · Shooting Range Trainer · Real-time 3D · Unity-ready
        </p>
        <h1 className="mt-3 text-3xl sm:text-4xl font-semibold tracking-tight">Range 7</h1>
        <p className="mt-3 max-w-2xl text-sm sm:text-base text-white/60 leading-relaxed">
          An indoor range for learning to shoot, built entirely in Rive. Stand at the line over your shooter's shoulder
          and work through six drills: fundamentals, recoil control, reaction, tracking, precision and judgement. Pick
          Recruit, Regular or Veteran, swap between iron sights, a reflex sight and a 6x scope, and earn stars to unlock
          the next drill. Each result comes with a coaching tip read from your shot group.
        </p>
        <p className="mt-3 text-xs font-mono text-white/40">
          Mouse aims · click or hold to fire · Space / AIM aims down sights · Shift holds breath · R reloads
        </p>
      </header>

      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pb-16">
        <section className="rounded-3xl border border-white/10 bg-[#0B0E12] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden">
          {/* min-w-0: a canvas's pixel width must never size its container. */}
          <div className="relative w-full min-w-0 aspect-video bg-black">
            <canvas
              ref={canvasRef}
              tabIndex={0}
              aria-label="Interactive shooting range. Move the mouse to aim, click to fire, press Space to aim down sights."
              className="w-full h-full block outline-none touch-none cursor-crosshair"
            />
            {status === 'loading' && (
              <div className="absolute inset-0 flex flex-col items-center justify-center" role="status">
                <div className="w-9 h-9 border-2 border-white/20 border-t-amber-400 rounded-full animate-spin mb-3" />
                <p className="text-xs font-mono uppercase tracking-widest text-white/55">Opening the range…</p>
              </div>
            )}
            {status === 'error' && (
              <div className="absolute inset-0 flex flex-col items-center justify-center p-6 text-center" role="alert">
                <ShieldAlert className="w-8 h-8 text-rose-400 mb-2" />
                <p className="text-sm font-semibold text-white mb-1">Runtime Error</p>
                <p className="text-xs text-white/50 font-mono max-w-md">{message}</p>
              </div>
            )}
          </div>

          {/* Host panel: what a game would see and do through the view model. */}
          <div className="grid md:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)] border-t border-white/10 bg-[#0C1015]">
            <div className="p-5 sm:p-6 md:border-r border-white/10 min-w-0">
              <p className="flex items-center gap-2 text-[10px] font-mono uppercase tracking-wider text-white/40">
                <Gamepad2 className="w-3.5 h-3.5" /> Act as the game
              </p>
              <p className="mt-2 text-xs text-white/55 leading-relaxed">
                Write settings into the view model{onMenu ? ':' : ' (from the drill menu):'}
              </p>
              <div className="mt-3 flex flex-wrap gap-2">
                {DIFFS.map((d, i) => (
                  <button key={d} type="button" disabled={!ready || !onMenu} onClick={() => write('difficulty', i, d)}
                    aria-pressed={settings.difficulty === i}
                    className={`px-3 py-2 rounded-lg text-xs font-semibold uppercase tracking-wider border transition active:scale-95 disabled:opacity-40 ${settings.difficulty === i ? 'border-amber-400 text-amber-100 bg-amber-400/20' : 'border-amber-400/30 text-amber-200/80 bg-amber-400/[0.04]'}`}>
                    {d}
                  </button>
                ))}
              </div>
              <div className="mt-2 flex flex-wrap gap-2">
                {SIGHTS.map((s, i) => (
                  <button key={s} type="button" disabled={!ready || !onMenu} onClick={() => write('sight', i, s)}
                    aria-pressed={settings.sight === i}
                    className={`px-3 py-2 rounded-lg text-xs font-semibold uppercase tracking-wider border transition active:scale-95 disabled:opacity-40 ${settings.sight === i ? 'border-sky-400 text-sky-100 bg-sky-400/20' : 'border-sky-400/30 text-sky-200/80 bg-sky-400/[0.04]'}`}>
                    {s}
                  </button>
                ))}
              </div>
              <div className="mt-4 flex items-center gap-3 text-xs text-white/55">
                <Star className="w-3.5 h-3.5 text-amber-400" />
                <span>Saved: {stars} / 18 stars</span>
                <button type="button" disabled={!ready} onClick={resetProgress}
                  className="ml-auto flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg bg-white/5 hover:bg-white/10 border border-white/10 text-white/70 transition disabled:opacity-40">
                  <RotateCcw className="w-3 h-3" /> Reset
                </button>
              </div>
            </div>
            <div className="p-5 sm:p-6 min-w-0">
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Events from the file</p>
              <ul className="mt-3 space-y-1.5 font-mono text-[11px] min-h-[104px]" aria-live="polite">
                {log.length === 0 && <li className="text-white/30">Finish a drill, or set a difficulty or optic, to see events arrive here.</li>}
                {log.map((e) => (
                  <li key={e.id} className="flex gap-3 min-w-0">
                    <span className="text-white/30 shrink-0">{e.time}</span>
                    <span className="break-words min-w-0" style={{ color: e.tone === 'ok' ? '#4ADE80' : '#67E8F9' }}>{e.text}</span>
                  </li>
                ))}
              </ul>
            </div>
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
            The range runs itself. The game restores <code className="text-amber-300/80">progress</code> and the
            settings, hands over the loadout from the Armory screen (<code className="text-amber-300/80">barrel</code>,{' '}
            <code className="text-amber-300/80">mag</code>, <code className="text-amber-300/80">stock</code>,{' '}
            <code className="text-amber-300/80">skin</code>), and listens for{' '}
            <code className="text-amber-300/80">drillComplete</code> to save stars.
          </p>
          <pre className="mt-4 p-5 rounded-2xl bg-[#0C1015] border border-white/10 overflow-x-auto text-[12px] leading-relaxed text-white/75 font-mono">
            <code>{UNITY_SNIPPET}</code>
          </pre>
        </section>

        <section className="mt-14">
          <h2 className="text-xl font-semibold tracking-tight">How it was built</h2>
          <ol className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
            {PIPELINE.map(({ icon: Icon, label, title, body }, i) => (
              <li key={label} className="p-5 rounded-2xl bg-white/[0.03] border border-white/10">
                <div className="flex items-center gap-2 text-amber-400/80">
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
            Character and animations: Adobe Mixamo. Range and rifle modelled in Blender for this piece; sounds
            synthesised for it. Fonts: Chakra Petch and Inter (both SIL Open Font License).
          </p>
        </section>
      </main>
    </div>
  );
}

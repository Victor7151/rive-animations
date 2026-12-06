import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Box, Cpu, Layers, Workflow, Gamepad2, ShieldAlert, Copy, Check, Keyboard, CornerDownLeft, Puzzle,
} from 'lucide-react';

/*
 * Lanternfall — a game menu system made in Rive.
 *
 * Title, Continue and Settings screens over a live storm-coast backdrop. The
 * lighthouse is a Blender model (lanternfall/tools/build_lighthouse.py ->
 * models/lighthouse.glb) parsed by Luau and drawn in a GPU Canvas; its lens
 * turns and the beam leaves it. One Luau "menu brain" owns keyboard, gamepad
 * and pointer input and only writes the `Menu` view model:
 *   in:  back (trigger)
 *   out: screen, newGame / credits / quit, loadSlot + slotChosen,
 *        settingChanged + settingKey / settingValue
 *
 * Needs a signed build (`npm run lanternfall:publish`) and `enableGPUCanvas`.
 */
const RIV_URL = '/lanternfall.riv';
const SCREENS = ['Title', 'Continue', 'Settings'];

const PIPELINE = [
  { icon: Box, label: 'Blender', title: 'A modelled lighthouse', body: 'A headless Blender script builds the banded tower, lantern room, turning lens, keeper\'s cottage and rocky headland, and exports one .glb with named materials.' },
  { icon: Cpu, label: 'Luau + WGSL', title: 'A live storm-coast scene', body: 'Sky, sea, rain, rolling fog and lightning are drawn in shaders. The model is lit by moon and lightning, and the beam always leaves the 3D lens.' },
  { icon: Puzzle, label: 'Components', title: 'Four reusable pieces', body: 'Menu items, save slots, tabs and option rows are stateful component artboards. Each lights up from a single focus number, eased by converters.' },
  { icon: Workflow, label: 'Menu brain', title: 'One owner for input', body: 'A focusable scripted layout takes keyboard, gamepad and pointer input, runs fog-wipe transitions and writes the view model. The visuals only read it.' },
  { icon: Layers, label: 'Settings', title: '4 tabs, 24 options', body: 'Choices and sliders with a live help panel. Every change fires settingChanged with a key and a value, ready for the game to save.' },
];

const UNITY_SNIPPET = `using Rive;
using UnityEngine;

public class LanternfallMenu : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("Menu");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);
    }

    // Wire these to the file's output triggers with your Rive Unity
    // version's trigger API: newGame, credits, quit, loadSlot, settingChanged.

    void OnLoadSlot()
    {
        int slot = (int)_vmi.GetNumberProperty("slotChosen").Value; // 0..2
        SaveSystem.Load(slot);
    }

    void OnSettingChanged()
    {
        string key   = _vmi.GetStringProperty("settingKey").Value;   // "master"
        string value = _vmi.GetStringProperty("settingValue").Value; // "80"
        GameSettings.Apply(key, value);
    }

    // A pause button or a platform back gesture can drive the menu too.
    public void Back() => _vmi.GetTriggerProperty("back").Trigger();
}`;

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

export default function LanternfallPage() {
  const canvasRef = useRef(null);
  const vmiRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');
  const [screen, setScreen] = useState(0);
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
      artboard: 'Lanternfall',
      stateMachine: 'Menu',
      autoplay: true,
      autoBind: false,
      enableGPUCanvas: true,
      // A canvas handed to the replay worker can never be reused, which breaks
      // React's double mount in dev.
      useReplayWorker: false,
      // The 16:9 menu is shown whole on every screen size.
      layout: new Layout({ fit: Fit.Contain, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Menu');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Menu view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);
        vmiRef.current = vmi;

        const listen = (prop, fn) => {
          if (!prop) return;
          prop.on(fn);
          subs.push(prop);
        };
        const screenProp = vmi.number('screen');
        listen(screenProp, () => setScreen(Math.round(screenProp.value)));
        listen(vmi.trigger('newGame'), () => pushLog('newGame', 'ok'));
        listen(vmi.trigger('credits'), () => pushLog('credits', 'ok'));
        listen(vmi.trigger('quit'), () => pushLog('quit', 'bad'));
        listen(vmi.trigger('loadSlot'), () =>
          pushLog(`loadSlot  →  slotChosen = ${vmi.number('slotChosen')?.value ?? '?'}`, 'ok'));
        listen(vmi.trigger('settingChanged'), () =>
          pushLog(`settingChanged  →  ${vmi.string('settingKey')?.value ?? ''} = ${vmi.string('settingValue')?.value ?? ''}`, 'set'));
        setStatus('ready');
        // Keys go to the canvas once it has DOM focus.
        canvas.focus({ preventScroll: true });
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load Lanternfall. Build a signed file with "npm run lanternfall:publish" ' +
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

  const back = useCallback(() => {
    vmiRef.current?.trigger('back')?.trigger();
    pushLog('host fired back', 'host');
    canvasRef.current?.focus({ preventScroll: true });
  }, [pushLog]);

  const ready = status === 'ready';

  return (
    <div className="min-h-screen bg-[#07090B] text-[#EDE6D6]">
      <header className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-10 pb-6">
        <p className="text-[11px] font-mono uppercase tracking-[0.25em] text-amber-300/70">
          Rive · Game Menu System · Real-time 3D · Unity-ready
        </p>
        <h1 className="mt-3 text-3xl sm:text-4xl font-semibold tracking-tight">Lanternfall</h1>
        <p className="mt-3 max-w-2xl text-sm sm:text-base text-white/60 leading-relaxed">
          The front end of a storm-coast horror game, built entirely in Rive. Title, Continue and Settings screens
          with fog-wipe transitions sit over a live scene: rain, rolling fog, lightning and a lighthouse modelled in
          Blender whose lens really turns. Play it with the keyboard, a gamepad, the mouse or touch.
        </p>
      </header>

      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pb-16">
        <section className="rounded-3xl border border-white/10 bg-[#0B0E10] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden">
          {/* min-w-0: a canvas's pixel width must never size its container. */}
          <div className="relative w-full min-w-0 aspect-video bg-black">
            <canvas
              ref={canvasRef}
              tabIndex={0}
              aria-label="Interactive game menu. Use the arrow keys, Enter and Escape, a gamepad, or click the menu items."
              className="w-full h-full block outline-none"
              onPointerDown={(e) => e.currentTarget.focus({ preventScroll: true })}
            />
            {status === 'loading' && (
              <div className="absolute inset-0 flex flex-col items-center justify-center" role="status">
                <div className="w-9 h-9 border-2 border-white/20 border-t-amber-300 rounded-full animate-spin mb-3" />
                <p className="text-xs font-mono uppercase tracking-widest text-white/55">Lighting the lamp…</p>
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

          {/* Host panel: what a game would see through the view model. */}
          <div className="grid md:grid-cols-[1fr_1.3fr] border-t border-white/10 bg-[#0C1013]">
            <div className="p-5 sm:p-6 md:border-r border-white/10">
              <p className="flex items-center gap-2 text-[10px] font-mono uppercase tracking-wider text-white/40">
                <Gamepad2 className="w-3.5 h-3.5" /> Act as the game
              </p>
              <p className="mt-2 text-xs text-white/55 leading-relaxed">
                Screen now: <span className="text-amber-300">{SCREENS[screen] ?? '—'}</span>. A pause button or the
                phone's back gesture would fire <code className="text-amber-300/80">back</code>, just like Esc.
              </p>
              <button type="button" disabled={!ready || screen === 0} onClick={back}
                className="mt-4 px-4 py-2.5 rounded-xl text-xs font-semibold uppercase tracking-wider flex items-center gap-2 border border-amber-300/40 text-amber-200 bg-amber-300/[0.06] transition active:scale-95 disabled:opacity-40">
                <CornerDownLeft className="w-4 h-4" /> Fire back
              </button>
              <p className="mt-5 flex items-start gap-2 text-[11px] text-white/45 leading-relaxed">
                <Keyboard className="w-3.5 h-3.5 mt-0.5 shrink-0" />
                <span>Arrows / WASD move · Enter confirms · Esc goes back · Q / E switch settings tabs · a gamepad works too.</span>
              </p>
            </div>
            <div className="p-5 sm:p-6">
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Triggers from the file</p>
              <ul className="mt-3 space-y-1.5 font-mono text-[11px] min-h-[104px]" aria-live="polite">
                {log.length === 0 && <li className="text-white/30">Load a save, start a new game or change a setting to see events arrive here.</li>}
                {log.map((e) => (
                  <li key={e.id} className="flex gap-3">
                    <span className="text-white/30">{e.time}</span>
                    <span style={{ color: e.tone === 'ok' ? '#4ADE80' : e.tone === 'bad' ? '#FB7185' : e.tone === 'set' ? '#FCD34D' : '#67E8F9' }}>{e.text}</span>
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
            The menu runs itself; the game only listens. Outputs: <code className="text-amber-300/80">newGame</code>,{' '}
            <code className="text-amber-300/80">credits</code>, <code className="text-amber-300/80">quit</code>,{' '}
            <code className="text-amber-300/80">loadSlot</code> with <code className="text-amber-300/80">slotChosen</code>, and{' '}
            <code className="text-amber-300/80">settingChanged</code> with <code className="text-amber-300/80">settingKey</code> /{' '}
            <code className="text-amber-300/80">settingValue</code>. Input: <code className="text-amber-300/80">back</code>.
          </p>
          <pre className="mt-4 p-5 rounded-2xl bg-[#0C1013] border border-white/10 overflow-x-auto text-[12px] leading-relaxed text-white/75 font-mono">
            <code>{UNITY_SNIPPET}</code>
          </pre>
        </section>

        <section className="mt-14">
          <h2 className="text-xl font-semibold tracking-tight">How it was built</h2>
          <ol className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
            {PIPELINE.map(({ icon: Icon, label, title, body }, i) => (
              <li key={label} className="p-5 rounded-2xl bg-white/[0.03] border border-white/10">
                <div className="flex items-center gap-2 text-amber-300/80">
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
            Fonts: Cinzel Decorative and Inter (both SIL Open Font License). Lighthouse modelled in Blender for this piece.
          </p>
        </section>
      </main>
    </div>
  );
}

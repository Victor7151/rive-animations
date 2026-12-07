import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Box, Cpu, Layers, Workflow, Crosshair, ShieldAlert, Copy, Check, Gamepad2, Sparkles,
} from 'lucide-react';

/*
 * Armory — a weapon inspect and loadout screen made in Rive.
 *
 * The KV-7 Tempest is a Blender model (armory/tools/build_rifle.py ->
 * models/rifle.glb) with three parts per slot, parsed by Luau and drawn in a
 * GPU Canvas with a WGSL shader. The script owns the loadout and writes the
 * `Loadout` view model; the panel is markup bound to it.
 *   in:  sight, barrel, mag, stock (0..2), skin (0..3), inspect (0/1),
 *        equip / resetView (triggers)
 *   out: rarity (0..3), rarityText, powerText, ammoText, val1..val6,
 *        equipped (trigger)
 *
 * Needs a signed build (`npm run armory:publish`) and `enableGPUCanvas`.
 */
const RIV_URL = '/armory.riv';
const SLOTS = [
  { key: 'sight', names: ['Iron Sights', 'Reflex', '6x Scope'] },
  { key: 'barrel', names: ['Flash Hider', 'Suppressor', 'Compensator'] },
  { key: 'mag', names: ['Standard 30', 'Extended 45', 'Drum 75'] },
  { key: 'stock', names: ['Fixed', 'Skeleton', 'Heavy Brace'] },
];
const SKINS = ['Gunmetal', 'Dune', 'Glacier', 'Ember'];
const RARITY = [
  { name: 'Common', color: '#9EABB8' },
  { name: 'Rare', color: '#388CFF' },
  { name: 'Epic', color: '#AD5CFF' },
  { name: 'Legendary', color: '#FFB82E' },
];
const PRESETS = [
  { name: 'Stealth', pick: [1, 1, 0, 1], skin: 0 },
  { name: 'Desert CQB', pick: [1, 2, 1, 1], skin: 1 },
  { name: 'Marksman', pick: [2, 2, 1, 2], skin: 2 },
  { name: 'Overkill', pick: [2, 1, 2, 2], skin: 3 },
];

const PIPELINE = [
  { icon: Box, label: 'Blender', title: 'A modular rifle', body: 'A headless Blender script builds the receiver and three swappable parts for each of four slots, with named materials, and exports one .glb.' },
  { icon: Cpu, label: 'Luau + WGSL', title: 'A studio in a shader', body: 'Luau parses the model into a GPU Canvas. The shader adds studio reflections, camo, glowing ember veins, a rarity spotlight and the dissolve.' },
  { icon: Crosshair, label: 'Inspect', title: 'A camera that follows you', body: 'Drag to orbit and scroll to zoom. Changing a part frames that slot, and inspect mode slides the panel away for a slow turntable.' },
  { icon: Layers, label: 'Stats', title: 'Compare before you pick', body: 'Hovering a part previews its stat changes as green and red deltas. Rarity and power come from the tiers of the parts and the finish.' },
  { icon: Workflow, label: 'View model', title: 'The game owns the save', body: 'Every choice lives in the Loadout view model, so a game can restore a loadout, read the stats, and hear "equipped".' },
];

const UNITY_SNIPPET = `using Rive;
using UnityEngine;

public class ArmoryScreen : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("Loadout");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);

        // Restore the player's saved loadout.
        var save = PlayerLoadout.Load();
        _vmi.GetNumberProperty("sight").Value  = save.Sight;   // 0..2
        _vmi.GetNumberProperty("barrel").Value = save.Barrel;
        _vmi.GetNumberProperty("mag").Value    = save.Mag;
        _vmi.GetNumberProperty("stock").Value  = save.Stock;
        _vmi.GetNumberProperty("skin").Value   = save.Skin;    // 0..3
    }

    // Wire this to the "equipped" trigger with your Rive Unity version's API.
    void OnEquipped()
    {
        PlayerLoadout.Save(new PlayerLoadout {
            Sight  = (int)_vmi.GetNumberProperty("sight").Value,
            Barrel = (int)_vmi.GetNumberProperty("barrel").Value,
            Mag    = (int)_vmi.GetNumberProperty("mag").Value,
            Stock  = (int)_vmi.GetNumberProperty("stock").Value,
            Skin   = (int)_vmi.GetNumberProperty("skin").Value,
        });
        int rarity = (int)_vmi.GetNumberProperty("rarity").Value; // 0..3
        Weapons.Equip("kv7", rarity);
    }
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

function readLoadout(vmi) {
  const n = (k) => Math.round(vmi.number(k)?.value ?? 0);
  return { pick: SLOTS.map((s) => n(s.key)), skin: n('skin'), rarity: n('rarity'), power: vmi.string('powerText')?.value ?? '' };
}

export default function ArmoryPage() {
  const canvasRef = useRef(null);
  const vmiRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');
  const [loadout, setLoadout] = useState(null);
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
      artboard: 'Armory',
      stateMachine: 'Loadout',
      autoplay: true,
      autoBind: false,
      enableGPUCanvas: true,
      // A canvas handed to the replay worker can never be reused, which breaks
      // React's double mount in dev.
      useReplayWorker: false,
      // The 16:9 screen is shown whole on every screen size.
      layout: new Layout({ fit: Fit.Contain, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Loadout');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Loadout view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);
        vmiRef.current = vmi;

        const listen = (prop, fn) => {
          if (!prop) return;
          prop.on(fn);
          subs.push(prop);
        };
        const refresh = () => setLoadout(readLoadout(vmi));
        ['sight', 'barrel', 'mag', 'stock', 'skin', 'rarity'].forEach((k) => listen(vmi.number(k), refresh));
        listen(vmi.string('powerText'), refresh);
        listen(vmi.trigger('equipped'), () => {
          const l = readLoadout(vmi);
          const parts = l.pick.map((p, i) => SLOTS[i].names[p]).join(' · ');
          pushLog(`equipped  →  ${RARITY[l.rarity]?.name ?? ''} · ${SKINS[l.skin]} · ${parts}`, 'ok');
        });
        refresh();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load Armory. Build a signed file with "npm run armory:publish" ' +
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

  const applyPreset = useCallback((preset) => {
    const vmi = vmiRef.current;
    if (!vmi) return;
    SLOTS.forEach((s, i) => {
      const p = vmi.number(s.key);
      if (p) p.value = preset.pick[i];
    });
    const skin = vmi.number('skin');
    if (skin) skin.value = preset.skin;
    pushLog(`host loaded "${preset.name}"`, 'host');
  }, [pushLog]);

  const ready = status === 'ready';
  const rarity = loadout ? RARITY[loadout.rarity] : null;

  return (
    <div className="min-h-screen bg-[#07090B] text-[#E8EDF2]">
      <header className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-10 pb-6">
        <p className="text-[11px] font-mono uppercase tracking-[0.25em] text-orange-400/80">
          Rive · Weapon Inspect &amp; Loadout · Real-time 3D · Unity-ready
        </p>
        <h1 className="mt-3 text-3xl sm:text-4xl font-semibold tracking-tight">Armory</h1>
        <p className="mt-3 max-w-2xl text-sm sm:text-base text-white/60 leading-relaxed">
          A shooter's loadout screen, built entirely in Rive around a rifle modelled in Blender. Swap optics, muzzles,
          magazines and stocks and watch each part dissolve into place. Hover a part to compare its stats before you
          pick it, try four finishes, and climb from Common to Legendary. Drag to orbit, scroll to zoom, or inspect it
          full screen.
        </p>
      </header>

      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pb-16">
        <section className="rounded-3xl border border-white/10 bg-[#0B0E12] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden">
          {/* min-w-0: a canvas's pixel width must never size its container. */}
          <div className="relative w-full min-w-0 aspect-video bg-black">
            <canvas
              ref={canvasRef}
              aria-label="Interactive weapon loadout. Click parts and finishes, drag the weapon to rotate, scroll to zoom."
              className="w-full h-full block outline-none touch-none"
            />
            {status === 'loading' && (
              <div className="absolute inset-0 flex flex-col items-center justify-center" role="status">
                <div className="w-9 h-9 border-2 border-white/20 border-t-orange-400 rounded-full animate-spin mb-3" />
                <p className="text-xs font-mono uppercase tracking-widest text-white/55">Opening the armory…</p>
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
                Restore a saved loadout by writing the view model:
              </p>
              <div className="mt-3 flex flex-wrap gap-2">
                {PRESETS.map((p) => (
                  <button key={p.name} type="button" disabled={!ready} onClick={() => applyPreset(p)}
                    className="px-3 py-2 rounded-lg text-xs font-semibold uppercase tracking-wider border border-orange-400/40 text-orange-200 bg-orange-400/[0.06] transition active:scale-95 disabled:opacity-40">
                    {p.name}
                  </button>
                ))}
              </div>
              <p className="mt-4 flex items-center gap-2 text-xs text-white/55">
                <Sparkles className="w-3.5 h-3.5" />
                Now:{' '}
                {rarity ? (
                  <span><span style={{ color: rarity.color }}>{rarity.name}</span> · power {loadout.power} · {SKINS[loadout.skin]}</span>
                ) : '—'}
              </p>
            </div>
            <div className="p-5 sm:p-6 min-w-0">
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Events from the file</p>
              <ul className="mt-3 space-y-1.5 font-mono text-[11px] min-h-[104px]" aria-live="polite">
                {log.length === 0 && <li className="text-white/30">Press EQUIP in the scene, or load a preset, to see events arrive here.</li>}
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
            The screen runs itself. The game writes <code className="text-orange-300/80">sight</code>,{' '}
            <code className="text-orange-300/80">barrel</code>, <code className="text-orange-300/80">mag</code>,{' '}
            <code className="text-orange-300/80">stock</code> and <code className="text-orange-300/80">skin</code> to
            restore a loadout, and listens for <code className="text-orange-300/80">equipped</code> to save it. Stats,
            rarity and power are there to read too.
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
                <div className="flex items-center gap-2 text-orange-400/80">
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
            Fonts: Chakra Petch and Inter (both SIL Open Font License). Rifle modelled in Blender for this piece.
          </p>
        </section>
      </main>
    </div>
  );
}

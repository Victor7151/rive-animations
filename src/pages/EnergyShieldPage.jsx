import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import { Box, Cpu, Layers, Zap, Workflow, Crosshair, RotateCcw, Skull, ShieldAlert, MousePointer2 } from 'lucide-react';

/*
 * Energy Shield — a Blender model rendered in real time inside Rive.
 *
 * energy_shield.glb (base, core, shield) ships inside the .riv as a blob. A
 * Luau script parses it and draws it into a GPU Canvas; WGSL shaders do the
 * hex dome, fresnel glow, ripples and cracks; a state machine runs
 * Off → Activate → Idle → Hit → Damaged → Break off a `health` view model value.
 *
 * Needs a signed build (`npm run shield:publish`) and `enableGPUCanvas`:
 * without it the web runtime draws no GPU Canvas content at all.
 */
const RIV_URL = '/energy-shield.riv';
const HIT_DAMAGE = 15;

const PIPELINE = [
  {
    icon: Box,
    label: 'Blender',
    title: 'Modelled as three objects',
    body: 'A cylinder base, an icosphere power core and a half-sphere dome, exported together as one .glb.',
  },
  {
    icon: Layers,
    label: 'Blob asset',
    title: 'The .glb rides inside the .riv',
    body: 'No conversion step: the binary glTF is embedded as-is and read by name at load.',
  },
  {
    icon: Cpu,
    label: 'Luau + GPU Canvas',
    title: 'Parsed and drawn in real time',
    body: 'A script reads the glTF JSON and buffers, uploads the meshes and renders them with a camera, lights and depth.',
  },
  {
    icon: Zap,
    label: 'WGSL',
    title: 'Hexagons, fresnel and ripples',
    body: 'The dome shader layers a hex grid, an edge glow, impact ripples, cracks and a red shift as health drops.',
  },
  {
    icon: Workflow,
    label: 'State machine',
    title: 'Six states, one health value',
    body: 'Off, Activate, Idle, Hit, Damaged and Break are driven by a 0–100 health value the HUD and buttons share.',
  },
];

const STATES = [
  { name: 'Off', note: 'powered down' },
  { name: 'Activate', note: 'ramps up' },
  { name: 'Idle', note: 'stable field' },
  { name: 'Hit', note: 'flash + ripple' },
  { name: 'Damaged', note: 'below 40, cracks' },
  { name: 'Break', note: 'flicker, fade out' },
];

function healthColor(h) {
  if (h <= 0) return '#5A1410';
  if (h < 40) return '#FF2E1F';
  return '#19E6FF';
}

export default function EnergyShieldPage() {
  const canvasRef = useRef(null);
  const vmiRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');
  const [health, setHealth] = useState(100);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return undefined;

    RuntimeLoader.setWasmUrl('/rive.wasm');
    RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
    RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

    let healthProp = null;
    let compactProp = null;
    const smallScreen = window.matchMedia('(max-width: 640px)');
    const applyCompact = () => {
      if (compactProp) compactProp.value = smallScreen.matches;
    };
    const rive = new Rive({
      src: RIV_URL,
      canvas,
      artboard: 'Energy Shield',
      stateMachine: 'Shield Machine',
      autoplay: true,
      autoBind: false,
      enableGPUCanvas: true,
      // Keep rendering on this thread: a canvas handed to the replay worker
      // can never be reused, which breaks React's double mount in dev.
      useReplayWorker: false,
      // Layout fit: the artboard takes the canvas's size and its layout reflows,
      // so the 3D viewport fills a square phone canvas as well as a wide one.
      layout: new Layout({ fit: Fit.Layout, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Shield');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Shield view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);
        vmiRef.current = vmi;
        healthProp = vmi.number('health');
        if (healthProp) {
          setHealth(healthProp.value);
          healthProp.on(() => setHealth(healthProp.value));
        }
        // Phones: hide the in-scene HUD (this page's panel shows the same
        // health and buttons) so the 3D gets the whole canvas.
        compactProp = vmi.boolean('compact');
        applyCompact();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load the shield. Build a signed file with "npm run shield:publish" ' +
            '(web runtimes reject unsigned scripts). ' + (typeof err === 'string' ? err : '')
        );
      },
    });

    const onResize = () => rive.resizeDrawingSurfaceToCanvas();
    window.addEventListener('resize', onResize);
    smallScreen.addEventListener('change', applyCompact);
    return () => {
      window.removeEventListener('resize', onResize);
      smallScreen.removeEventListener('change', applyCompact);
      if (healthProp) healthProp.off();
      vmiRef.current = null;
      rive.cleanup();
    };
  }, []);

  // Same contract as the in-file buttons: write health first, then fire.
  const hit = useCallback((damage) => {
    const vmi = vmiRef.current;
    if (!vmi) return;
    const h = vmi.number('health');
    if (h) h.value = Math.max(0, h.value - damage);
    const t = vmi.trigger('hit');
    if (t) t.trigger();
  }, []);

  const reset = useCallback(() => {
    const vmi = vmiRef.current;
    if (!vmi) return;
    const h = vmi.number('health');
    if (h) h.value = 100;
    const t = vmi.trigger('reset');
    if (t) t.trigger();
  }, []);

  const ready = status === 'ready';
  const color = healthColor(health);

  return (
    <div className="min-h-screen bg-[#05070B] text-white">
      <header className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-10 pb-6">
        <p className="text-[11px] font-mono uppercase tracking-[0.25em] text-cyan-300/70">
          Blender → Rive · Real-time 3D
        </p>
        <h1 className="mt-3 text-3xl sm:text-4xl font-semibold tracking-tight">Energy Shield</h1>
        <p className="mt-3 max-w-2xl text-sm sm:text-base text-white/60 leading-relaxed">
          A sci-fi shield modelled in Blender and brought to life in Rive. The mesh is rendered live in a GPU
          Canvas, the dome is a custom WGSL shader, and a state machine reacts to every hit. Drag to orbit,
          then try to break it.
        </p>
      </header>

      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pb-16">
        <div className="rounded-3xl border border-white/10 bg-[#0B0D13] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden grid grid-cols-[minmax(0,1fr)] lg:grid-cols-[minmax(0,1fr)_320px]">
          {/* min-w-0 + minmax(0,…): otherwise the canvas's pixel width (CSS × DPR)
              sizes the grid track and pushes the page wider than a phone screen. */}
          <section className="relative min-w-0 bg-[#04070D] border-b lg:border-b-0 lg:border-r border-white/10">
            <div className="relative w-full aspect-square sm:aspect-[3/2]">
              <canvas
                ref={canvasRef}
                aria-label="Interactive 3D energy shield. Drag to orbit; use Hit and Reset to damage and restore it."
                className="w-full h-full block cursor-grab active:cursor-grabbing"
                style={{ touchAction: 'none' }}
              />
              {status === 'loading' && (
                <div className="absolute inset-0 flex flex-col items-center justify-center" role="status">
                  <div className="w-9 h-9 border-2 border-white/20 border-t-cyan-300 rounded-full animate-spin mb-3" />
                  <p className="text-xs font-mono uppercase tracking-widest text-white/55">Charging shield…</p>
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
          </section>

          <aside className="p-6 flex flex-col gap-6 bg-[#0F121A]">
            <div>
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Shield health</p>
              <div className="mt-2 flex items-baseline gap-2">
                <span className="text-4xl font-semibold tabular-nums" style={{ color }}>
                  {Math.round(health)}
                </span>
                <span className="text-xs font-mono text-white/40">/ 100</span>
              </div>
              <div className="mt-3 h-2 rounded-full bg-white/5 overflow-hidden">
                <div
                  className="h-full rounded-full transition-all duration-300"
                  style={{ width: `${Math.max(0, Math.min(100, health))}%`, background: color }}
                />
              </div>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <button
                type="button"
                disabled={!ready}
                onClick={() => hit(HIT_DAMAGE)}
                className="py-3 rounded-xl text-xs font-bold uppercase tracking-wider flex items-center justify-center gap-2 border border-orange-400/60 bg-orange-500/10 text-orange-200 hover:bg-orange-500/20 active:scale-95 transition disabled:opacity-40"
              >
                <Crosshair className="w-4 h-4" /> Hit
              </button>
              <button
                type="button"
                disabled={!ready}
                onClick={reset}
                className="py-3 rounded-xl text-xs font-bold uppercase tracking-wider flex items-center justify-center gap-2 border border-cyan-400/60 bg-cyan-500/10 text-cyan-100 hover:bg-cyan-500/20 active:scale-95 transition disabled:opacity-40"
              >
                <RotateCcw className="w-4 h-4" /> Reset
              </button>
              <button
                type="button"
                disabled={!ready || health <= 0}
                onClick={() => hit(100)}
                className="col-span-2 py-2.5 rounded-xl text-[11px] font-semibold uppercase tracking-wider flex items-center justify-center gap-2 border border-white/10 bg-white/[0.03] text-white/70 hover:bg-white/[0.07] active:scale-95 transition disabled:opacity-40"
              >
                <Skull className="w-3.5 h-3.5" /> Break it in one hit
              </button>
            </div>

            <div>
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40 mb-2">States</p>
              <ul className="grid grid-cols-2 gap-2">
                {STATES.map((s) => (
                  <li key={s.name} className="px-3 py-2 rounded-lg bg-white/[0.03] border border-white/10">
                    <p className="text-xs font-medium text-white">{s.name}</p>
                    <p className="text-[10px] font-mono text-white/40">{s.note}</p>
                  </li>
                ))}
              </ul>
            </div>

            <p className="mt-auto flex items-center gap-2 text-[11px] text-white/40">
              <MousePointer2 className="w-3.5 h-3.5" /> Drag the scene to orbit the camera.
            </p>
          </aside>
        </div>

        <section className="mt-14">
          <h2 className="text-xl font-semibold tracking-tight">How it was built</h2>
          <ol className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
            {PIPELINE.map(({ icon: Icon, label, title, body }, i) => (
              <li key={label} className="p-5 rounded-2xl bg-white/[0.03] border border-white/10">
                <div className="flex items-center gap-2 text-cyan-300/80">
                  <span className="text-[10px] font-mono">{String(i + 1).padStart(2, '0')}</span>
                  <Icon className="w-4 h-4" />
                  <span className="text-[10px] font-mono uppercase tracking-wider">{label}</span>
                </div>
                <p className="mt-3 text-sm font-medium text-white">{title}</p>
                <p className="mt-1.5 text-xs leading-relaxed text-white/55">{body}</p>
              </li>
            ))}
          </ol>
        </section>
      </main>
    </div>
  );
}

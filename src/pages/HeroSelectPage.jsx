import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Box, Cpu, Layers, Workflow, Gamepad2, ShieldAlert, Copy, Check, Lock, Unlock, Sparkles, Hand, Wand2,
} from 'lucide-react';

/*
 * Hero Select — a Unity-ready character select screen made in Rive.
 *
 * Mixamo's Remy (converted from FBX by hero-select/tools/mixamo_convert.py)
 * and the Energy Shield base are parsed by Luau scripts and rendered in a GPU
 * Canvas: skinned mocap with blended clips, textured skins recoloured per
 * rarity, a scan-line skin swap, a hologram for the locked Mythic, and magic
 * VFX timed to the cast animation.
 * Everything the host needs is on the `HeroSelect` view model:
 *   in:  skin, mythicUnlocked, stat*, emote/attack/confirm triggers
 *   out: skinName, skinRarity, rarityColor, lockedIn/denied triggers
 *
 * Needs a signed build (`npm run hero:publish`) and `enableGPUCanvas`.
 */
const RIV_URL = '/hero-select.riv';

const SKINS = [
  { name: 'Street', rarity: 'Common', color: '#94A3B8', swatch: '#E07A3A' },
  { name: 'Frost Byte', rarity: 'Rare', color: '#38BDF8', swatch: '#38B8FF' },
  { name: 'Void Walker', rarity: 'Epic', color: '#A855F7', swatch: '#8C33F2' },
  { name: 'Solar Crown', rarity: 'Legendary', color: '#FBBF24', swatch: '#FFB31F' },
  { name: 'Prism', rarity: 'Mythic', color: '#F43F5E', swatch: 'linear-gradient(135deg,#F24D99,#7C5CFF,#38E1C8)' },
];

const PIPELINE = [
  { icon: Box, label: 'Mixamo → Blender', title: 'Character and mocap', body: 'Remy plus seven mocap clips from Mixamo, merged by a headless Blender script into one .glb with named clips and diffuse textures.' },
  { icon: Cpu, label: 'Luau', title: 'A glTF animation runtime', body: 'Parses the 67-bone skeleton and clips, cross-fades them each frame into a bone palette, and finds the hands for the VFX.' },
  { icon: Layers, label: 'GPU Canvas', title: 'One draw call for the hero', body: '21k vertices in one buffer, skinned in the vertex shader. Rarity skins recolour the clothing textures; the pedestal is the Energy Shield base.' },
  { icon: Sparkles, label: 'WGSL VFX', title: 'Magic timed to the mocap', body: 'Rune circle, hand orbs, 280 GPU sparks, a light pillar, a shockwave and camera shake, keyed to the moment the hands hit the ground.' },
  { icon: Workflow, label: 'State machine', title: 'Browse, Denied, Locked In', body: 'Locked-skin logic lives in transition conditions; states fire lockedIn / denied triggers back to the host.' },
];

const UNITY_SNIPPET = `using Rive;
using UnityEngine;

public class HeroSelectController : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("HeroSelect");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);
    }

    // Feed the menu from your save data and hero definition.
    public void ShowHero(HeroData hero, bool ownsMythic)
    {
        _vmi.GetNumberProperty("statPower").Value = hero.power;   // 0..100
        _vmi.GetNumberProperty("statSpeed").Value = hero.speed;
        _vmi.GetNumberProperty("statArmor").Value = hero.armor;
        _vmi.GetNumberProperty("statTech").Value  = hero.tech;
        _vmi.GetNumberProperty("statRange").Value = hero.range;
        _vmi.GetBooleanProperty("mythicUnlocked").Value = ownsMythic;
        _vmi.GetNumberProperty("skin").Value = hero.equippedSkin; // 0..4
    }

    // Read back what the player picked.
    public string SelectedSkinName =>
        _vmi.GetStringProperty("skinName").Value;

    // "lockedIn" and "denied" are view-model triggers the state machine
    // fires: subscribe to them with your Rive Unity version's trigger API.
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

export default function HeroSelectPage() {
  const canvasRef = useRef(null);
  const vmiRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');
  const [skin, setSkin] = useState(0);
  const [unlocked, setUnlocked] = useState(false);
  const [log, setLog] = useState([]);
  const [copied, copy] = useCopy(UNITY_SNIPPET);

  const pushLog = useCallback((text, tone) => {
    const time = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    setLog((l) => [{ id: Math.random(), time, text, tone }, ...l].slice(0, 5));
  }, []);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return undefined;

    RuntimeLoader.setWasmUrl('/rive.wasm');
    RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
    RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

    const subs = [];
    const smallScreen = window.matchMedia('(max-width: 640px)');
    let compactProp = null;
    const applyCompact = () => {
      if (compactProp) compactProp.value = smallScreen.matches;
    };

    const rive = new Rive({
      src: RIV_URL,
      canvas,
      artboard: 'Hero Select',
      stateMachine: 'Hero Machine',
      autoplay: true,
      autoBind: false,
      enableGPUCanvas: true,
      // A canvas handed to the replay worker can never be reused, which breaks
      // React's double mount in dev.
      useReplayWorker: false,
      // The artboard takes the canvas size and its layout reflows.
      layout: new Layout({ fit: Fit.Layout, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('HeroSelect');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no HeroSelect view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);
        vmiRef.current = vmi;

        const skinProp = vmi.number('skin');
        if (skinProp) {
          setSkin(skinProp.value);
          skinProp.on(() => setSkin(skinProp.value));
          subs.push(skinProp);
        }
        const unlockProp = vmi.boolean('mythicUnlocked');
        if (unlockProp) {
          unlockProp.on(() => setUnlocked(unlockProp.value));
          subs.push(unlockProp);
        }
        // Output triggers fired by the state machine.
        const lockedIn = vmi.trigger('lockedIn');
        if (lockedIn) {
          lockedIn.on(() => pushLog(`lockedIn  →  ${vmi.string('skinName')?.value ?? ''}`, 'ok'));
          subs.push(lockedIn);
        }
        const denied = vmi.trigger('denied');
        if (denied) {
          denied.on(() => pushLog('denied  →  Mythic is locked', 'bad'));
          subs.push(denied);
        }
        compactProp = vmi.boolean('compact');
        applyCompact();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load Hero Select. Build a signed file with "npm run hero:publish" ' +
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
      subs.forEach((p) => p.off());
      vmiRef.current = null;
      rive.cleanup();
    };
  }, [pushLog]);

  const setSkinValue = useCallback((i) => {
    const p = vmiRef.current?.number('skin');
    if (p) p.value = i;
  }, []);
  const fire = useCallback((name) => {
    const t = vmiRef.current?.trigger(name);
    if (t) t.trigger();
  }, []);
  const toggleUnlock = useCallback(() => {
    const p = vmiRef.current?.boolean('mythicUnlocked');
    if (!p) return;
    p.value = !p.value;
    setUnlocked(p.value);
    pushLog(`host set mythicUnlocked = ${p.value}`, 'host');
  }, [pushLog]);

  const ready = status === 'ready';
  const current = SKINS[Math.max(0, Math.min(4, Math.round(skin)))];

  return (
    <div className="min-h-screen bg-[#05070B] text-white">
      <header className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-10 pb-6">
        <p className="text-[11px] font-mono uppercase tracking-[0.25em] text-cyan-300/70">
          Rive · Real-time 3D · Unity-ready
        </p>
        <h1 className="mt-3 text-3xl sm:text-4xl font-semibold tracking-tight">Hero Select</h1>
        <p className="mt-3 max-w-2xl text-sm sm:text-base text-white/60 leading-relaxed">
          A character select screen built entirely in Rive: Mixamo's Remy with real mocap, rendered live in a GPU
          Canvas. Five rarity skins with a scan-line swap, a locked Mythic shown as a hologram, a magic attack with
          VFX timed to the animation, and a state machine that reports lock-ins back to the game. Drag to turn him.
        </p>
      </header>

      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pb-16">
        <section className="rounded-3xl border border-white/10 bg-[#0B0D13] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden">
          {/* min-w-0: a canvas's pixel width must never size its container. */}
          <div className="relative w-full min-w-0 aspect-[4/5] sm:aspect-video">
            <canvas
              ref={canvasRef}
              aria-label="Interactive 3D hero select screen. Pick a skin, emote, cast a spell, and select the hero; drag the hero to rotate it."
              className="w-full h-full block cursor-grab active:cursor-grabbing"
              style={{ touchAction: 'none' }}
            />
            {status === 'loading' && (
              <div className="absolute inset-0 flex flex-col items-center justify-center" role="status">
                <div className="w-9 h-9 border-2 border-white/20 border-t-cyan-300 rounded-full animate-spin mb-3" />
                <p className="text-xs font-mono uppercase tracking-widest text-white/55">Summoning Remy…</p>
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

          {/* Phones: the file hides its own panel and skin bar; these drive the same view model. */}
          <div className="sm:hidden p-5 border-t border-white/10 bg-[#0F121A] space-y-5">
            <div>
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Remy · Skin</p>
              <p className="mt-1 text-lg font-semibold">{current.name}</p>
              <p className="text-[11px] font-mono uppercase tracking-widest" style={{ color: current.color }}>
                {current.rarity}{current.rarity === 'Mythic' && !unlocked ? ' · locked' : ''}
              </p>
            </div>
            <div className="grid grid-cols-5 gap-2" role="radiogroup" aria-label="Skin">
              {SKINS.map((s, i) => {
                const active = Math.round(skin) === i;
                return (
                  <button
                    key={s.name}
                    type="button"
                    role="radio"
                    aria-checked={active}
                    aria-label={`${s.name}, ${s.rarity}`}
                    disabled={!ready}
                    onClick={() => setSkinValue(i)}
                    className="aspect-square rounded-xl border flex items-center justify-center transition disabled:opacity-40"
                    style={{ borderColor: active ? s.color : 'rgba(255,255,255,0.1)', background: active ? `${s.color}1A` : 'rgba(255,255,255,0.03)' }}
                  >
                    <span className="w-6 h-6 rounded-full" style={{ background: s.swatch }} />
                  </button>
                );
              })}
            </div>
            <div className="grid grid-cols-2 gap-3">
              <button type="button" disabled={!ready} onClick={() => fire('emote')}
                className="py-3 rounded-xl text-xs font-bold uppercase tracking-wider flex items-center justify-center gap-2 border border-white/15 bg-white/[0.04] active:scale-95 transition disabled:opacity-40">
                <Hand className="w-4 h-4" /> Emote
              </button>
              <button type="button" disabled={!ready} onClick={() => fire('attack')}
                className="py-3 rounded-xl text-xs font-bold uppercase tracking-wider flex items-center justify-center gap-2 border border-white/15 bg-white/[0.04] active:scale-95 transition disabled:opacity-40">
                <Wand2 className="w-4 h-4" /> Cast
              </button>
              <button type="button" disabled={!ready} onClick={() => fire('confirm')}
                className="col-span-2 py-3.5 rounded-xl text-sm font-extrabold uppercase tracking-[0.2em] text-[#041017] bg-cyan-400 active:scale-95 transition disabled:opacity-40">
                Select hero
              </button>
            </div>
          </div>

          {/* Host panel: what a game would do through the view model. */}
          <div className="grid md:grid-cols-[1fr_1.3fr] border-t border-white/10 bg-[#0B0E15]">
            <div className="p-5 sm:p-6 md:border-r border-white/10">
              <p className="flex items-center gap-2 text-[10px] font-mono uppercase tracking-wider text-white/40">
                <Gamepad2 className="w-3.5 h-3.5" /> Act as the game
              </p>
              <p className="mt-2 text-xs text-white/55 leading-relaxed">
                In a game, Unity would unlock the Mythic skin when the player earns it. Flip it here, then select Prism.
              </p>
              <button type="button" disabled={!ready} onClick={toggleUnlock}
                className="mt-4 px-4 py-2.5 rounded-xl text-xs font-semibold uppercase tracking-wider flex items-center gap-2 border transition active:scale-95 disabled:opacity-40"
                style={{ borderColor: unlocked ? '#4ADE80' : 'rgba(244,63,94,0.6)', color: unlocked ? '#4ADE80' : '#FDA4AF', background: unlocked ? 'rgba(74,222,128,0.08)' : 'rgba(244,63,94,0.08)' }}>
                {unlocked ? <Unlock className="w-4 h-4" /> : <Lock className="w-4 h-4" />}
                Mythic {unlocked ? 'unlocked' : 'locked'}
              </button>
            </div>
            <div className="p-5 sm:p-6">
              <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Triggers from the file</p>
              <ul className="mt-3 space-y-1.5 font-mono text-[11px] min-h-[88px]" aria-live="polite">
                {log.length === 0 && <li className="text-white/30">Select a skin to see lockedIn / denied arrive here.</li>}
                {log.map((e) => (
                  <li key={e.id} className="flex gap-3">
                    <span className="text-white/30">{e.time}</span>
                    <span style={{ color: e.tone === 'ok' ? '#4ADE80' : e.tone === 'bad' ? '#FB7185' : '#67E8F9' }}>{e.text}</span>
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
            The menu is driven entirely through its view model, so the game only sets data and listens for the result.
            Inputs: <code className="text-cyan-300/80">skin</code>, <code className="text-cyan-300/80">mythicUnlocked</code>, five stats and the
            emote / attack (cast) / confirm triggers. Outputs: <code className="text-cyan-300/80">skinName</code>,{' '}
            <code className="text-cyan-300/80">skinRarity</code>, <code className="text-cyan-300/80">lockedIn</code>, <code className="text-cyan-300/80">denied</code>.
          </p>
          <pre className="mt-4 p-5 rounded-2xl bg-[#0B0E15] border border-white/10 overflow-x-auto text-[12px] leading-relaxed text-white/75 font-mono">
            <code>{UNITY_SNIPPET}</code>
          </pre>
        </section>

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
          <p className="mt-8 text-xs text-white/40 leading-relaxed">
            Character and animations: Remy and seven mocap clips from Adobe Mixamo, used under Mixamo's terms
            (the source files are not redistributed). Pedestal: the base from the Energy Shield piece. Font: JetBrains Mono (OFL).
          </p>
        </section>
      </main>
    </div>
  );
}

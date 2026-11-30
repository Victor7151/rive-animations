import React, { useState, useEffect, useRef, useCallback } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Gauge,
  Zap,
  Compass,
  ShieldAlert,
  Play,
  Sliders,
  Code2,
  Copy,
  Check,
  ExternalLink,
  Award,
  Sparkles,
  ChevronUp,
  ChevronDown,
  RotateCcw,
} from 'lucide-react';

const UNITY_CSHARP_SNIPPET = `using Rive;
using UnityEngine;

public class ApexHudController : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("Telemetry");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);
        _vmi.GetBooleanProperty("autoDrive").Value = false;
    }

    public void UpdateTelemetry(float kmh, float rpm, int gear,
                                float boostPct, bool nitroActive,
                                float headingDeg, bool absActive, bool tcsActive)
    {
        _vmi.GetNumberProperty("speed").Value = kmh;
        _vmi.GetNumberProperty("rpm").Value = rpm;
        _vmi.GetNumberProperty("gear").Value = gear;
        _vmi.GetNumberProperty("boost").Value = boostPct;
        _vmi.GetBooleanProperty("isBoosting").Value = nitroActive;
        _vmi.GetNumberProperty("heading").Value = headingDeg;
        _vmi.GetBooleanProperty("abs").Value = absActive;
        _vmi.GetBooleanProperty("tcs").Value = tcsActive;
    }
}`;

const RIVE_EDITOR_URL = 'https://editor.rive.app/file/apex-racing-hud/2762376';

export default function RacingHudPage() {
  const [autoDrive, setAutoDrive] = useState(true);
  const [speed, setSpeed] = useState(278);
  const [rpm, setRpm] = useState(8200);
  const [gear, setGear] = useState(6);
  const [boost, setBoost] = useState(65);
  const [isBoosting, setIsBoosting] = useState(false);
  const [heading, setHeading] = useState(320);
  const [tcs, setTcs] = useState(false);
  const [abs, setAbs] = useState(false);
  const [comboScore, setComboScore] = useState(1250);

  const [isLoaded, setIsLoaded] = useState(false);
  const [hasError, setHasError] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [copiedUnity, setCopiedUnity] = useState(false);

  const riveCanvasRef = useRef(null);
  const backdropCanvasRef = useRef(null);
  const riveRef = useRef(null);
  const telemetryRef = useRef({
    speed: 278,
    isBoosting: false,
    autoDrive: true,
    heading: 320,
  });

  useEffect(() => {
    telemetryRef.current = { speed, isBoosting, autoDrive, heading };
  }, [speed, isBoosting, autoDrive, heading]);

  const syncRiveTelemetry = useCallback((updates) => {
    try {
      const rive = riveRef.current;
      if (!rive) return;

      let vmi = rive.viewModelInstance;
      if (!vmi) {
        const vm = rive.viewModelByName('Telemetry');
        if (vm) {
          vmi = vm.defaultInstance();
          rive.bindViewModelInstance(vmi);
        }
      }
      if (!vmi) return;

      const setNum = (name, val) => {
        const p = vmi.number(name);
        if (p) p.value = Number(val);
      };
      const setBool = (name, val) => {
        const p = vmi.boolean(name);
        if (p) p.value = Boolean(val);
      };

      if ('autoDrive' in updates) setBool('autoDrive', updates.autoDrive);
      if ('speed' in updates) setNum('speed', updates.speed);
      if ('rpm' in updates) setNum('rpm', updates.rpm);
      if ('gear' in updates) setNum('gear', updates.gear);
      if ('boost' in updates) setNum('boost', updates.boost);
      if ('isBoosting' in updates) setBool('isBoosting', updates.isBoosting);
      if ('heading' in updates) setNum('heading', updates.heading);
      if ('tcs' in updates) setBool('tcs', updates.tcs);
      if ('abs' in updates) setBool('abs', updates.abs);
      if ('comboScore' in updates) setNum('comboScore', updates.comboScore);

      rive.bind();
      rive.startRendering();
    } catch (err) {
      console.error('[Apex HUD] Error syncing ViewModel:', err);
    }
  }, []);

  // Initialize Rive HUD Runtime
  useEffect(() => {
    const canvas = riveCanvasRef.current;
    if (!canvas) return;
    let riveInstance = null;

    try {
      RuntimeLoader.setWasmUrl('/rive.wasm');
      RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
      RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

      riveInstance = new Rive({
        src: '/apex-racing-hud.riv',
        canvas,
        artboard: 'Apex Racing HUD',
        stateMachine: 'HUD State Machine',
        autoplay: true,
        layout: new Layout({
          fit: Fit.Contain,
          alignment: Alignment.Center,
        }),
        onLoad: () => {
          window.__racingHudRive = riveInstance;
          if (riveInstance) {
            riveInstance.resizeDrawingSurfaceToCanvas();
            const vm = riveInstance.viewModelByName('Telemetry');
            if (vm) {
              const vmi = vm.defaultInstance();
              riveInstance.bindViewModelInstance(vmi);
            }
            syncRiveTelemetry({
              autoDrive,
              speed,
              rpm,
              gear,
              boost,
              isBoosting,
              heading,
              tcs,
              abs,
              comboScore,
            });
            setTimeout(() => {
              if (riveInstance) riveInstance.resizeDrawingSurfaceToCanvas();
            }, 100);
          }
          setIsLoaded(true);
          setHasError(false);
        },
        onLoadError: (err) => {
          console.error('[Apex HUD] Load error:', err);
          setHasError(true);
          setErrorMessage(typeof err === 'string' ? err : 'Failed to load Apex Racing HUD .riv');
        },
      });

      riveRef.current = riveInstance;

      const onResize = () => {
        if (riveInstance) riveInstance.resizeDrawingSurfaceToCanvas();
      };
      window.addEventListener('resize', onResize);

      return () => {
        window.removeEventListener('resize', onResize);
        if (riveInstance) riveInstance.cleanup();
      };
    } catch (err) {
      setHasError(true);
      setErrorMessage(err?.message || 'Runtime initialization error');
    }
  }, [syncRiveTelemetry]);

  // Procedural Alpine / Synth Highway Backdrop Animation
  useEffect(() => {
    const canvas = backdropCanvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    let rafId = 0;
    let roadOffset = 0;
    let lastTime = performance.now();

    const drawBackdrop = (now) => {
      const dt = Math.min((now - lastTime) / 1000, 0.05);
      lastTime = now;

      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const rect = canvas.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0) {
        const w = Math.floor(rect.width * dpr);
        const h = Math.floor(rect.height * dpr);
        if (canvas.width !== w || canvas.height !== h) {
          canvas.width = w;
          canvas.height = h;
        }
      }

      const w = canvas.width;
      const h = canvas.height;
      if (w === 0 || h === 0) {
        rafId = requestAnimationFrame(drawBackdrop);
        return;
      }

      const t = telemetryRef.current;
      const effectiveSpeed = t.autoDrive ? 240 + Math.sin(now * 0.0012) * 55 : t.speed;
      const speedNorm = Math.max(0.05, effectiveSpeed / 320);
      roadOffset = (roadOffset + dt * (1.2 + speedNorm * 8.0)) % 1.0;

      // Sky dusk gradient
      const horizonY = h * 0.48;
      const skyGrad = ctx.createLinearGradient(0, 0, 0, horizonY);
      skyGrad.addColorStop(0, '#070A12');
      skyGrad.addColorStop(0.55, '#131A2E');
      skyGrad.addColorStop(0.85, '#2A2242');
      skyGrad.addColorStop(1, t.isBoosting ? '#004E66' : '#D97736');
      ctx.fillStyle = skyGrad;
      ctx.fillRect(0, 0, w, horizonY);

      // Sun / horizon glow
      const sunX = w * 0.48 + ((t.heading - 320) * 0.4);
      const sunGlow = ctx.createRadialGradient(sunX, horizonY, 4, sunX, horizonY, w * 0.32);
      sunGlow.addColorStop(0, t.isBoosting ? 'rgba(0, 229, 255, 0.7)' : 'rgba(255, 190, 110, 0.75)');
      sunGlow.addColorStop(0.35, t.isBoosting ? 'rgba(0, 140, 255, 0.22)' : 'rgba(235, 110, 60, 0.25)');
      sunGlow.addColorStop(1, 'rgba(0, 0, 0, 0)');
      ctx.fillStyle = sunGlow;
      ctx.fillRect(0, 0, w, horizonY + h * 0.15);

      // Mountain silhouette layers
      ctx.fillStyle = '#0D111C';
      ctx.beginPath();
      ctx.moveTo(0, horizonY);
      const peaks = [0, 0.12, 0.22, 0.35, 0.48, 0.62, 0.74, 0.88, 1.0];
      const heights = [0.06, 0.14, 0.08, 0.17, 0.05, 0.13, 0.19, 0.09, 0.07];
      peaks.forEach((px, i) => {
        ctx.lineTo(px * w, horizonY - heights[i] * h);
      });
      ctx.lineTo(w, horizonY);
      ctx.closePath();
      ctx.fill();

      // Road ground plane
      const groundGrad = ctx.createLinearGradient(0, horizonY, 0, h);
      groundGrad.addColorStop(0, '#10131D');
      groundGrad.addColorStop(0.25, '#0B0D14');
      groundGrad.addColorStop(1, '#050609');
      ctx.fillStyle = groundGrad;
      ctx.fillRect(0, horizonY, w, h - horizonY);

      // Perspective Asphalt Road Trapezoid
      const roadTopW = w * 0.06;
      const roadBotW = w * 0.88;
      const centerX = w * 0.5;
      ctx.fillStyle = '#141720';
      ctx.beginPath();
      ctx.moveTo(centerX - roadTopW * 0.5, horizonY);
      ctx.lineTo(centerX + roadTopW * 0.5, horizonY);
      ctx.lineTo(centerX + roadBotW * 0.5, h);
      ctx.lineTo(centerX - roadBotW * 0.5, h);
      ctx.closePath();
      ctx.fill();

      // Edge neon / reflective shoulder rails
      ctx.strokeStyle = t.isBoosting ? 'rgba(0, 229, 255, 0.55)' : 'rgba(255, 180, 90, 0.4)';
      ctx.lineWidth = 2.5 * dpr;
      ctx.beginPath();
      ctx.moveTo(centerX - roadTopW * 0.5, horizonY);
      ctx.lineTo(centerX - roadBotW * 0.5, h);
      ctx.moveTo(centerX + roadTopW * 0.5, horizonY);
      ctx.lineTo(centerX + roadBotW * 0.5, h);
      ctx.stroke();

      // Moving perspective center dashes & grid chevrons
      const numDashes = 12;
      for (let i = 0; i < numDashes; i++) {
        const z0 = ((i + roadOffset) / numDashes);
        const z1 = ((i + 0.45 + roadOffset) / numDashes);
        const p0 = Math.pow(z0, 2.2);
        const p1 = Math.pow(Math.min(z1, 1.0), 2.2);
        const y0 = horizonY + p0 * (h - horizonY);
        const y1 = horizonY + p1 * (h - horizonY);
        if (y1 <= y0) continue;

        ctx.strokeStyle = `rgba(255, 255, 255, ${0.15 + p0 * 0.55})`;
        ctx.lineWidth = (1 + p0 * 5) * dpr;
        ctx.beginPath();
        ctx.moveTo(centerX, y0);
        ctx.lineTo(centerX, y1);
        ctx.stroke();
      }

      // Dynamic cyan speed lines on edges when going fast or boosting
      if (speedNorm > 0.55 || t.isBoosting) {
        const lineAlpha = t.isBoosting ? 0.35 : (speedNorm - 0.55) * 0.45;
        ctx.strokeStyle = `rgba(0, 229, 255, ${lineAlpha})`;
        ctx.lineWidth = 1.5 * dpr;
        for (let s = 0; s < 14; s++) {
          const angle = ((s / 14) * Math.PI * 2) + (now * 0.0002);
          const rIn = w * 0.28 + ((s * 37 + now * 0.45) % (w * 0.14));
          const rOut = rIn + (t.isBoosting ? 95 : 45) * dpr;
          ctx.beginPath();
          ctx.moveTo(centerX + Math.cos(angle) * rIn, horizonY + Math.sin(angle) * rIn * 0.55);
          ctx.lineTo(centerX + Math.cos(angle) * rOut, horizonY + Math.sin(angle) * rOut * 0.55);
          ctx.stroke();
        }
      }

      rafId = requestAnimationFrame(drawBackdrop);
    };

    rafId = requestAnimationFrame(drawBackdrop);
    return () => cancelAnimationFrame(rafId);
  }, []);

  const applyManualUpdate = (patch) => {
    setAutoDrive(false);
    const fullPatch = { autoDrive: false, ...patch };
    if ('speed' in patch) setSpeed(patch.speed);
    if ('rpm' in patch) setRpm(patch.rpm);
    if ('gear' in patch) setGear(patch.gear);
    if ('boost' in patch) setBoost(patch.boost);
    if ('isBoosting' in patch) setIsBoosting(patch.isBoosting);
    if ('heading' in patch) setHeading(patch.heading);
    if ('tcs' in patch) setTcs(patch.tcs);
    if ('abs' in patch) setAbs(patch.abs);
    if ('comboScore' in patch) setComboScore(patch.comboScore);
    syncRiveTelemetry(fullPatch);
  };

  const toggleAutoDrive = (nextVal) => {
    setAutoDrive(nextVal);
    syncRiveTelemetry({ autoDrive: nextVal });
  };

  const handleShift = (delta) => {
    const nextGear = Math.max(-1, Math.min(6, gear + delta));
    const targetRpm = delta > 0 ? 6400 : 8800;
    applyManualUpdate({ gear: nextGear, rpm: targetRpm });
  };

  const handleTriggerCombo = () => {
    const nextScore = comboScore + 250;
    setComboScore(nextScore);
    syncRiveTelemetry({ comboScore: nextScore });
  };

  const handleCopyUnity = () => {
    navigator.clipboard.writeText(UNITY_CSHARP_SNIPPET);
    setCopiedUnity(true);
    setTimeout(() => setCopiedUnity(false), 2000);
  };

  const gearLabel = gear < 0 ? 'R' : gear === 0 ? 'N' : String(gear);

  return (
    <div className="min-h-screen bg-[#07090E] text-white selection:bg-cyan-500/30 font-sans pb-14">
      {/* Top Studio Header */}
      <header className="border-b border-white/10 bg-[#0A0D14]/90 backdrop-blur-xl sticky top-0 z-40">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 h-16 flex items-center justify-between">
          <div className="flex items-center gap-3">
            <div className="w-8 h-8 rounded-lg bg-gradient-to-br from-cyan-400 to-blue-600 flex items-center justify-center shadow-lg shadow-cyan-500/20">
              <Gauge className="w-4 h-4 text-black" />
            </div>
            <div>
              <h1 className="text-sm font-semibold tracking-wider uppercase text-white flex items-center gap-2">
                Apex Racing HUD
                <span className="text-[10px] px-2 py-0.5 rounded-full bg-cyan-400/15 text-cyan-300 border border-cyan-400/30 font-mono">
                  UNITY · UNREAL · WEB
                </span>
              </h1>
              <p className="text-xs text-white/45">
                AAA Dynamic Game Telemetry &amp; Vector HUD · ViewModel Data-Bound
              </p>
            </div>
          </div>

          <div className="flex items-center gap-3">
            <div className="hidden sm:flex items-center gap-2 px-3 py-1 rounded-full bg-white/5 border border-white/10 text-xs text-white/75 font-mono">
              <span className={`w-2 h-2 rounded-full ${isLoaded ? 'bg-cyan-400 animate-pulse' : 'bg-amber-400'}`} />
              {isLoaded ? '120 FPS Vector Live' : 'Booting Runtime...'}
            </div>
            <a
              href={RIVE_EDITOR_URL}
              target="_blank"
              rel="noopener noreferrer"
              className="flex items-center gap-1.5 px-3.5 py-1.5 rounded-lg bg-white/5 hover:bg-white/10 border border-white/10 text-xs font-medium text-white/85 transition-colors"
            >
              <span>Inspect in Rive</span>
              <ExternalLink className="w-3.5 h-3.5 text-cyan-400" />
            </a>
          </div>
        </div>
      </header>

      {/* Main Showcase Layout */}
      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-6 pb-16">
        <div className="rounded-3xl border border-white/10 bg-[#0B0D13] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden headphone-studio-grid">
          {/* LEFT: 16:9 Live Game HUD Viewport */}
          <div className="relative bg-[#07090E] flex flex-col justify-between p-4 sm:p-6 border-b lg:border-b-0 lg:border-r border-white/10">
            <div className="flex items-center justify-between mb-3">
              <div className="flex items-center gap-2">
                <span className="px-2.5 py-1 rounded-md bg-white/5 border border-white/10 text-[11px] font-mono text-cyan-300 flex items-center gap-1.5">
                  <Sparkles className="w-3.5 h-3.5" />
                  {autoDrive ? 'AI AUTODRIVE DEMO' : 'MANUAL ENGINE OVERRIDE'}
                </span>
                {isBoosting && (
                  <span className="px-2.5 py-1 rounded-md bg-rose-500/20 border border-rose-500/40 text-[11px] font-mono text-rose-300 animate-pulse">
                    NITRO ACTIVE
                  </span>
                )}
              </div>
              <span className="text-[11px] text-white/40 font-mono">1920 × 1080 · Rive Luau ScriptedDrawable</span>
            </div>

            {/* 16:9 Aspect Ratio Stage */}
            <div className="relative w-full aspect-video rounded-2xl overflow-hidden border border-white/10 bg-black shadow-inner">
              {/* Procedural Animated Game Highway Backdrop */}
              <canvas
                ref={backdropCanvasRef}
                className="absolute inset-0 w-full h-full object-cover pointer-events-none"
              />

              {/* Transparent Rive HUD Overlay */}
              <canvas
                ref={riveCanvasRef}
                className="relative z-10 w-full h-full block"
                style={{ opacity: isLoaded ? 1 : 0, transition: 'opacity 0.35s ease' }}
              />

              {!isLoaded && !hasError && (
                <div className="absolute inset-0 z-20 flex flex-col items-center justify-center bg-[#090B10]/85 backdrop-blur-sm">
                  <div className="w-9 h-9 border-2 border-cyan-400/20 border-t-cyan-400 rounded-full animate-spin mb-3" />
                  <p className="text-xs font-mono uppercase tracking-widest text-white/60">
                    Loading Apex Racing HUD…
                  </p>
                </div>
              )}

              {hasError && (
                <div className="absolute inset-0 z-20 flex flex-col items-center justify-center bg-[#090B10]/90 p-6 text-center">
                  <ShieldAlert className="w-8 h-8 text-rose-400 mb-2" />
                  <p className="text-sm font-semibold text-white mb-1">HUD Runtime Error</p>
                  <p className="text-xs text-white/50 font-mono max-w-md">{errorMessage}</p>
                </div>
              )}
            </div>

            {/* Bottom Key Architecture Strips */}
            <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 mt-4">
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Data Binding</p>
                <p className="text-xs font-medium text-white mt-0.5">10 ViewModel Inputs</p>
              </div>
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Physics Engine</p>
                <p className="text-xs font-medium text-white mt-0.5">Spring Needle + Redline</p>
              </div>
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Target Engines</p>
                <p className="text-xs font-medium text-cyan-300 mt-0.5">Unity · Unreal · Web</p>
              </div>
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Resolution</p>
                <p className="text-xs font-medium text-white mt-0.5">Infinite 4K/8K Vector</p>
              </div>
            </div>
          </div>

          {/* RIGHT: Telemetry Controls & Unity Engine Bridge */}
          <div className="bg-[#0F121A] flex flex-col max-h-[820px] overflow-y-auto custom-scrollbar">
            <div className="px-6 py-4 border-b border-white/10 flex items-center justify-between sticky top-0 bg-[#0F121A]/95 backdrop-blur-md z-20">
              <div className="flex items-center gap-2">
                <Sliders className="w-4 h-4 text-cyan-400" />
                <span className="text-xs font-bold uppercase tracking-widest text-white/90">
                  Engine Telemetry Sim
                </span>
              </div>
              <button
                onClick={() => toggleAutoDrive(!autoDrive)}
                className={`px-2.5 py-1 rounded-full text-[11px] font-mono font-semibold flex items-center gap-1.5 border transition-all ${
                  autoDrive
                    ? 'bg-cyan-400/20 text-cyan-300 border-cyan-400/50'
                    : 'bg-white/5 text-white/60 border-white/15 hover:text-white'
                }`}
              >
                <Play className="w-3 h-3 fill-current" />
                {autoDrive ? 'Auto-Drive ON' : 'Auto-Drive OFF'}
              </button>
            </div>

            <div className="p-6 space-y-6">
              {/* Speed & RPM Sliders */}
              <div className="space-y-4">
                <div>
                  <div className="flex justify-between text-xs mb-1.5">
                    <span className="text-white/70 font-medium">Vehicle Speed</span>
                    <span className="font-mono text-cyan-300 font-semibold">{speed} km/h</span>
                  </div>
                  <input
                    type="range"
                    min="0"
                    max="340"
                    value={speed}
                    onChange={(e) => applyManualUpdate({ speed: Number(e.target.value) })}
                    className="w-full accent-cyan-400 cursor-pointer"
                  />
                </div>

                <div>
                  <div className="flex justify-between text-xs mb-1.5">
                    <span className="text-white/70 font-medium">Engine RPM</span>
                    <span className={`font-mono font-semibold ${rpm > 8200 ? 'text-rose-400' : 'text-amber-300'}`}>
                      {rpm.toLocaleString()} RPM
                    </span>
                  </div>
                  <input
                    type="range"
                    min="800"
                    max="10000"
                    step="100"
                    value={rpm}
                    onChange={(e) => applyManualUpdate({ rpm: Number(e.target.value) })}
                    className="w-full accent-amber-400 cursor-pointer"
                  />
                </div>
              </div>

              {/* Sequential Gearbox & Nitro Trigger */}
              <div className="grid grid-cols-2 gap-3 pt-2 border-t border-white/10">
                <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                  <span className="text-[10px] font-mono uppercase tracking-wider text-white/45 block mb-2">
                    Sequential Gear
                  </span>
                  <div className="flex items-center justify-between">
                    <button
                      onClick={() => handleShift(-1)}
                      className="p-1.5 rounded-lg bg-white/5 hover:bg-white/15 border border-white/10 transition-colors"
                      aria-label="Shift down"
                    >
                      <ChevronDown className="w-4 h-4" />
                    </button>
                    <span className="text-2xl font-bold font-mono text-amber-300">{gearLabel}</span>
                    <button
                      onClick={() => handleShift(1)}
                      className="p-1.5 rounded-lg bg-white/5 hover:bg-white/15 border border-white/10 transition-colors"
                      aria-label="Shift up"
                    >
                      <ChevronUp className="w-4 h-4" />
                    </button>
                  </div>
                </div>

                <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10 flex flex-col justify-between">
                  <span className="text-[10px] font-mono uppercase tracking-wider text-white/45 block mb-1">
                    Overtake Boost
                  </span>
                  <button
                    onClick={() => applyManualUpdate({ isBoosting: !isBoosting })}
                    className={`w-full py-2 px-3 rounded-lg text-xs font-bold uppercase tracking-wider flex items-center justify-center gap-1.5 transition-all ${
                      isBoosting
                        ? 'bg-gradient-to-r from-rose-500 to-amber-500 text-white shadow-lg shadow-rose-500/30'
                        : 'bg-cyan-400/15 text-cyan-300 border border-cyan-400/30 hover:bg-cyan-400/25'
                    }`}
                  >
                    <Zap className="w-3.5 h-3.5" />
                    {isBoosting ? 'Nitro Active' : 'Fire Nitro'}
                  </button>
                </div>
              </div>

              {/* Boost Level & Heading */}
              <div className="space-y-4">
                <div>
                  <div className="flex justify-between text-xs mb-1.5">
                    <span className="text-white/70 font-medium">Nitro Cell Charge</span>
                    <span className="font-mono text-cyan-300">{boost}%</span>
                  </div>
                  <input
                    type="range"
                    min="0"
                    max="100"
                    value={boost}
                    onChange={(e) => applyManualUpdate({ boost: Number(e.target.value) })}
                    className="w-full accent-cyan-400 cursor-pointer"
                  />
                </div>

                <div>
                  <div className="flex justify-between text-xs mb-1.5">
                    <span className="text-white/70 font-medium flex items-center gap-1.5">
                      <Compass className="w-3.5 h-3.5 text-white/50" />
                      Gyro Radar Heading
                    </span>
                    <span className="font-mono text-white/90">{heading}°</span>
                  </div>
                  <input
                    type="range"
                    min="0"
                    max="359"
                    value={heading}
                    onChange={(e) => applyManualUpdate({ heading: Number(e.target.value) })}
                    className="w-full accent-white cursor-pointer"
                  />
                </div>
              </div>

              {/* Assist Indicators & Skill Burst */}
              <div className="pt-2 border-t border-white/10 space-y-2.5">
                <span className="text-[10px] font-mono uppercase tracking-wider text-white/45 block">
                  Safety Assists &amp; Events
                </span>
                <div className="grid grid-cols-3 gap-2">
                  <button
                    onClick={() => applyManualUpdate({ abs: !abs })}
                    className={`py-2 px-2.5 rounded-xl border text-xs font-mono font-semibold transition-all ${
                      abs
                        ? 'bg-amber-400/20 border-amber-400 text-amber-300'
                        : 'bg-white/[0.03] border-white/10 text-white/50 hover:text-white'
                    }`}
                  >
                    ABS {abs ? 'ON' : 'OFF'}
                  </button>
                  <button
                    onClick={() => applyManualUpdate({ tcs: !tcs })}
                    className={`py-2 px-2.5 rounded-xl border text-xs font-mono font-semibold transition-all ${
                      tcs
                        ? 'bg-amber-400/20 border-amber-400 text-amber-300'
                        : 'bg-white/[0.03] border-white/10 text-white/50 hover:text-white'
                    }`}
                  >
                    TCS {tcs ? 'ON' : 'OFF'}
                  </button>
                  <button
                    onClick={handleTriggerCombo}
                    className="py-2 px-2.5 rounded-xl border border-amber-400/30 bg-amber-400/10 hover:bg-amber-400/20 text-xs font-mono font-semibold text-amber-300 flex items-center justify-center gap-1 transition-all"
                  >
                    <Award className="w-3.5 h-3.5" />
                    +250
                  </button>
                </div>

                {!autoDrive && (
                  <button
                    onClick={() => toggleAutoDrive(true)}
                    className="w-full py-2 rounded-xl bg-white/5 hover:bg-white/10 border border-white/10 text-xs font-medium text-white/80 flex items-center justify-center gap-1.5 transition-colors"
                  >
                    <RotateCcw className="w-3.5 h-3.5" />
                    Resume AI Track Demo Loop
                  </button>
                )}
              </div>

              {/* Unity C# ViewModel Integration Snippet */}
              <div className="pt-4 border-t border-white/10">
                <div className="flex items-center justify-between mb-2">
                  <span className="text-[10px] font-mono uppercase tracking-wider text-white/50 flex items-center gap-1.5">
                    <Code2 className="w-3.5 h-3.5 text-cyan-400" />
                    Unity C# Data-Binding Hook
                  </span>
                  <button
                    onClick={handleCopyUnity}
                    className="text-[11px] font-mono text-cyan-300 hover:text-cyan-200 flex items-center gap-1"
                  >
                    {copiedUnity ? <Check className="w-3.5 h-3.5" /> : <Copy className="w-3.5 h-3.5" />}
                    {copiedUnity ? 'Copied!' : 'Copy C#'}
                  </button>
                </div>
                <pre className="p-3.5 rounded-xl bg-[#07090E] border border-white/10 text-[10.5px] leading-relaxed font-mono text-cyan-100/80 overflow-x-auto custom-scrollbar">
                  {UNITY_CSHARP_SNIPPET}
                </pre>
              </div>
            </div>
          </div>
        </div>
      </main>
    </div>
  );
}

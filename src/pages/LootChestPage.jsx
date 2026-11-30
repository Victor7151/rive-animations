import React, { useState, useEffect, useRef, useCallback } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Gift,
  Sparkles,
  RefreshCw,
  RotateCcw,
  Code2,
  Copy,
  Check,
  ExternalLink,
  Play,
  Sliders,
  ShieldAlert,
  Layers,
} from 'lucide-react';

const RARITY_TIERS = [
  { id: 0, label: 'Common', color: '#94A3B8', glow: 'rgba(148,163,184,0.18)', presetName: 'IRON AEGIS', presetStat: '+95 DEF  •  BLOCK +8%' },
  { id: 1, label: 'Rare', color: '#38BDF8', glow: 'rgba(56,189,248,0.22)', presetName: 'CRYO CORE', presetStat: '+180 MANA  •  CD -10%' },
  { id: 2, label: 'Epic', color: '#A855F7', glow: 'rgba(168,85,247,0.25)', presetName: 'VOID SHARD', presetStat: '+290 MAG  •  PIERCE +15%' },
  { id: 3, label: 'Legendary', color: '#FBBF24', glow: 'rgba(251,191,36,0.28)', presetName: 'SOLAR CROWN', presetStat: '+340 ALL  •  REGEN +14%' },
  { id: 4, label: 'Mythic', color: '#F43F5E', glow: 'rgba(244,63,94,0.32)', presetName: 'ASTRAL BLADE', presetStat: '+420 ATK  •  CRIT +18%' },
];

const MATERIAL_PRESETS = [
  { id: 0, label: 'Royal Mahogany', sub: 'Wood & Gold', primary: '#6E2E17', accent: '#D49A34' },
  { id: 1, label: 'Obsidian Vault', sub: 'Stone & Brass', primary: '#252B3B', accent: '#B07C38' },
  { id: 2, label: 'Cyber Titanium', sub: 'Steel & Chrome', primary: '#475569', accent: '#DCE6F2' },
];

const UNITY_CSHARP_SNIPPET = `using Rive;
using UnityEngine;

public class LootChestController : MonoBehaviour
{
    [SerializeField] private RiveWidget riveWidget;
    private ViewModelInstance _vmi;

    void Start()
    {
        var vm = riveWidget.Artboard.ViewModelByName("LootChest");
        _vmi = vm.CreateDefaultInstance();
        riveWidget.Artboard.BindViewModelInstance(_vmi);
        _vmi.GetBooleanProperty("autoDemo").Value = false;
    }

    public void TriggerReward(int rarityTier, int materialPreset, string itemName, string statLine)
    {
        _vmi.GetNumberProperty("rarity").Value = rarityTier; // 0..4
        _vmi.GetNumberProperty("materialPreset").Value = materialPreset; // 0..2
        _vmi.GetStringProperty("rewardName").Value = itemName;
        _vmi.GetStringProperty("rewardStat").Value = statLine;
        _vmi.GetBooleanProperty("isFlipped").Value = false;
        _vmi.GetBooleanProperty("isOpen").Value = true;
    }

    public void FlipCard() =>
        _vmi.GetBooleanProperty("isFlipped").Value = true;
}`;

const RIVE_EDITOR_URL = 'https://editor.rive.app/file/loot-chest-reveal/2762455';

export default function LootChestPage() {
  const [rarity, setRarity] = useState(4);
  const [materialPreset, setMaterialPreset] = useState(0);
  const [isOpen, setIsOpen] = useState(false);
  const [isFlipped, setIsFlipped] = useState(false);
  const [autoDemo, setAutoDemo] = useState(true);
  const [rewardName, setRewardName] = useState('ASTRAL BLADE');
  const [rewardStat, setRewardStat] = useState('+420 ATK  •  CRIT +18%');

  const [isLoaded, setIsLoaded] = useState(false);
  const [hasError, setHasError] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [copiedUnity, setCopiedUnity] = useState(false);

  const canvasRef = useRef(null);
  const riveRef = useRef(null);

  const activeTier = RARITY_TIERS[rarity] || RARITY_TIERS[4];

  const syncRive = useCallback((updates) => {
    try {
      const rive = riveRef.current;
      if (!rive) return;

      let vmi = rive.viewModelInstance;
      if (!vmi) {
        const vm = rive.viewModelByName('LootChest');
        if (vm) {
          vmi = vm.defaultInstance();
          rive.bindViewModelInstance(vmi);
        }
      }
      if (!vmi) return;

      if ('rarity' in updates) {
        const p = vmi.number('rarity');
        if (p) p.value = Number(updates.rarity);
      }
      if ('materialPreset' in updates) {
        const p = vmi.number('materialPreset');
        if (p) p.value = Number(updates.materialPreset);
      }
      if ('isOpen' in updates) {
        const p = vmi.boolean('isOpen');
        if (p) p.value = Boolean(updates.isOpen);
      }
      if ('isFlipped' in updates) {
        const p = vmi.boolean('isFlipped');
        if (p) p.value = Boolean(updates.isFlipped);
      }
      if ('autoDemo' in updates) {
        const p = vmi.boolean('autoDemo');
        if (p) p.value = Boolean(updates.autoDemo);
      }
      if ('rewardName' in updates) {
        const p = vmi.string('rewardName');
        if (p) p.value = String(updates.rewardName);
      }
      if ('rewardStat' in updates) {
        const p = vmi.string('rewardStat');
        if (p) p.value = String(updates.rewardStat);
      }
      if ('pointerX' in updates) {
        const p = vmi.number('pointerX');
        if (p) p.value = Number(updates.pointerX);
      }
      if ('pointerY' in updates) {
        const p = vmi.number('pointerY');
        if (p) p.value = Number(updates.pointerY);
      }

      rive.bind();
      rive.startRendering();
    } catch (err) {
      console.error('[LootChest Rive] Sync error:', err);
    }
  }, []);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    let riveInstance = null;

    try {
      RuntimeLoader.setWasmUrl('/rive.wasm');
      RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
      RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

      riveInstance = new Rive({
        src: '/loot-chest-reveal.riv',
        canvas,
        artboard: 'Loot Chest Reveal',
        stateMachine: 'Chest State Machine',
        autoplay: true,
        layout: new Layout({
          fit: Fit.Contain,
          alignment: Alignment.Center,
        }),
        onLoad: () => {
          window.__lootChestRive = riveInstance;
          if (riveInstance) {
            riveInstance.resizeDrawingSurfaceToCanvas();
            const vm = riveInstance.viewModelByName('LootChest');
            if (vm) {
              const vmi = vm.defaultInstance();
              riveInstance.bindViewModelInstance(vmi);
            }
            syncRive({ rarity, materialPreset, isOpen, isFlipped, autoDemo, rewardName, rewardStat });
            setTimeout(() => {
              if (riveInstance) riveInstance.resizeDrawingSurfaceToCanvas();
            }, 100);
          }
          setIsLoaded(true);
          setHasError(false);
        },
        onLoadError: (err) => {
          setHasError(true);
          setErrorMessage(typeof err === 'string' ? err : 'Failed to load Loot Chest Reveal .riv');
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
  }, [syncRive]);

  const handleSelectRarity = (tier) => {
    setRarity(tier.id);
    setRewardName(tier.presetName);
    setRewardStat(tier.presetStat);
    syncRive({
      rarity: tier.id,
      rewardName: tier.presetName,
      rewardStat: tier.presetStat,
    });
  };

  const handleOpenToggle = () => {
    const nextOpen = !isOpen;
    setAutoDemo(false);
    setIsOpen(nextOpen);
    if (!nextOpen) {
      setIsFlipped(false);
      syncRive({ autoDemo: false, isOpen: false, isFlipped: false });
    } else {
      syncRive({ autoDemo: false, isOpen: true, isFlipped: false });
    }
  };

  const handleFlipToggle = () => {
    const nextFlip = !isFlipped;
    setAutoDemo(false);
    if (!isOpen) {
      setIsOpen(true);
      setIsFlipped(true);
      syncRive({ autoDemo: false, isOpen: true, isFlipped: true });
    } else {
      setIsFlipped(nextFlip);
      syncRive({ autoDemo: false, isFlipped: nextFlip });
    }
  };

  const handleStageMouseMove = (e) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const nx = ((e.clientX - rect.left) / rect.width) * 2 - 1;
    const ny = ((e.clientY - rect.top) / rect.height) * 2 - 1;
    syncRive({ pointerX: nx, pointerY: ny });
  };

  const handleCopyUnity = () => {
    navigator.clipboard.writeText(UNITY_CSHARP_SNIPPET);
    setCopiedUnity(true);
    setTimeout(() => setCopiedUnity(false), 2000);
  };

  return (
    <div className="min-h-screen bg-[#07090E] text-white selection:bg-rose-500/30 font-sans pb-14">
      {/* Studio Header */}
      <header className="border-b border-white/10 bg-[#0A0D14]/90 backdrop-blur-xl sticky top-0 z-40">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 h-16 flex items-center justify-between">
          <div className="flex items-center gap-3">
            <div
              className="w-8 h-8 rounded-lg flex items-center justify-center shadow-lg transition-colors"
              style={{ background: activeTier.color }}
            >
              <Gift className="w-4 h-4 text-black" />
            </div>
            <div>
              <h1 className="text-sm font-semibold tracking-wider uppercase text-white flex items-center gap-2">
                Loot Chest &amp; Card Reveal
                <span className="text-[10px] px-2 py-0.5 rounded-full bg-white/10 text-white/85 border border-white/15 font-mono">
                  GACHA · RPG · UNITY
                </span>
              </h1>
              <p className="text-xs text-white/45">
                3D Mesh &amp; PBR Matcap Shading, Drag-to-Orbit &amp; Holographic Card Reveal
              </p>
            </div>
          </div>

          <div className="flex items-center gap-3">
            <div className="hidden sm:flex items-center gap-2 px-3 py-1 rounded-full bg-white/5 border border-white/10 text-xs text-white/75 font-mono">
              <span className="w-2 h-2 rounded-full animate-pulse" style={{ backgroundColor: activeTier.color }} />
              {activeTier.label} Tier
            </div>
            <a
              href={RIVE_EDITOR_URL}
              target="_blank"
              rel="noopener noreferrer"
              className="flex items-center gap-1.5 px-3.5 py-1.5 rounded-lg bg-white/5 hover:bg-white/10 border border-white/10 text-xs font-medium text-white/85 transition-colors"
            >
              <span>Inspect in Rive</span>
              <ExternalLink className="w-3.5 h-3.5 text-white/70" />
            </a>
          </div>
        </div>
      </header>

      {/* Main Split-Screen Studio */}
      <main className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 pt-6 pb-16">
        <div className="rounded-3xl border border-white/10 bg-[#0B0D13] shadow-[0_30px_100px_rgba(0,0,0,0.85)] overflow-hidden headphone-studio-grid">
          {/* LEFT: Interactive Chest & Card Stage */}
          <div
            className="relative bg-[#07090E] flex flex-col justify-between p-4 sm:p-6 border-b lg:border-b-0 lg:border-r border-white/10 overflow-hidden"
            onMouseMove={handleStageMouseMove}
            onMouseLeave={() => syncRive({ pointerX: 0, pointerY: 0 })}
          >
            {/* Dynamic Rarity Radial Spotlight */}
            <div
              className="absolute inset-0 pointer-events-none transition-all duration-500"
              style={{
                background: `radial-gradient(circle at 50% 55%, ${activeTier.glow} 0%, rgba(7,9,14,0) 68%)`,
              }}
            />

            <div className="relative z-10 flex items-center justify-between mb-2">
              <span className="px-2.5 py-1 rounded-md bg-white/5 border border-white/10 text-[11px] font-mono text-white/80 flex items-center gap-1.5">
                <Sparkles className="w-3.5 h-3.5" style={{ color: activeTier.color }} />
                {autoDemo ? 'AUTO-DEMO LOOP' : isOpen ? (isFlipped ? 'REWARD REVEALED' : 'TAP CARD TO FLIP') : 'CHEST LOCKED'}
              </span>
              <span className="text-[11px] text-white/40 font-mono hidden sm:inline">
                Drag to Orbit 3D Chest · Tap to Open
              </span>
            </div>

            <div className="relative z-10 w-full aspect-[5/4] max-h-[580px] flex items-center justify-center">
              <canvas
                ref={canvasRef}
                className="w-full h-full block cursor-pointer"
                style={{ opacity: isLoaded ? 1 : 0, transition: 'opacity 0.35s ease' }}
              />

              {!isLoaded && !hasError && (
                <div className="absolute inset-0 flex flex-col items-center justify-center">
                  <div className="w-9 h-9 border-2 border-white/20 border-t-white rounded-full animate-spin mb-3" />
                  <p className="text-xs font-mono uppercase tracking-widest text-white/55">
                    Loading Loot Chest Runtime…
                  </p>
                </div>
              )}

              {hasError && (
                <div className="absolute inset-0 flex flex-col items-center justify-center p-6 text-center">
                  <ShieldAlert className="w-8 h-8 text-rose-400 mb-2" />
                  <p className="text-sm font-semibold text-white mb-1">Runtime Error</p>
                  <p className="text-xs text-white/50 font-mono max-w-md">{errorMessage}</p>
                </div>
              )}
            </div>

            <div className="relative z-10 grid grid-cols-3 gap-3 mt-3">
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">3D Renderer</p>
                <p className="text-xs font-medium text-white mt-0.5">PBR Matcap + Wood Grain</p>
              </div>
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">VFX &amp; Card</p>
                <p className="text-xs font-medium text-white mt-0.5">28 Particles + Holo Flip</p>
              </div>
              <div className="p-3 rounded-xl bg-white/[0.03] border border-white/10">
                <p className="text-[10px] font-mono uppercase tracking-wider text-white/40">Integration</p>
                <p className="text-xs font-medium text-white mt-0.5">9 ViewModel Bindings</p>
              </div>
            </div>
          </div>

          {/* RIGHT: Controls & Unity Bridge */}
          <div className="bg-[#0F121A] flex flex-col max-h-[820px] overflow-y-auto custom-scrollbar">
            <div className="px-6 py-4 border-b border-white/10 flex items-center justify-between sticky top-0 bg-[#0F121A]/95 backdrop-blur-md z-20">
              <div className="flex items-center gap-2">
                <Sliders className="w-4 h-4 text-white/80" />
                <span className="text-xs font-bold uppercase tracking-widest text-white/90">
                  Chest &amp; Loot Controls
                </span>
              </div>
              <button
                onClick={() => {
                  const next = !autoDemo;
                  setAutoDemo(next);
                  syncRive({ autoDemo: next });
                }}
                className={`px-2.5 py-1 rounded-full text-[11px] font-mono font-semibold flex items-center gap-1.5 border transition-all ${
                  autoDemo
                    ? 'bg-emerald-400/15 text-emerald-300 border-emerald-400/40'
                    : 'bg-white/5 text-white/60 border-white/15 hover:text-white'
                }`}
              >
                <Play className="w-3 h-3 fill-current" />
                {autoDemo ? 'Auto-Demo ON' : 'Manual Mode'}
              </button>
            </div>

            <div className="p-6 space-y-6">
              {/* Primary Action Triggers */}
              <div className="grid grid-cols-2 gap-3">
                <button
                  onClick={handleOpenToggle}
                  className="py-3 px-4 rounded-xl font-bold text-xs uppercase tracking-wider text-black transition-transform active:scale-95 flex items-center justify-center gap-2 shadow-lg"
                  style={{ backgroundColor: activeTier.color }}
                >
                  {isOpen && !autoDemo ? <RotateCcw className="w-4 h-4" /> : <Gift className="w-4 h-4" />}
                  {isOpen && !autoDemo ? 'Reset Chest' : 'Open Chest'}
                </button>

                <button
                  onClick={handleFlipToggle}
                  className="py-3 px-4 rounded-xl font-bold text-xs uppercase tracking-wider bg-white/10 hover:bg-white/15 border border-white/15 text-white transition-transform active:scale-95 flex items-center justify-center gap-2"
                >
                  <RefreshCw className="w-4 h-4" />
                  {isFlipped && !autoDemo ? 'Show Back' : 'Flip Card'}
                </button>
              </div>

              {/* Rarity Tier Selector */}
              <div className="pt-2 border-t border-white/10">
                <span className="text-[10px] font-mono uppercase tracking-wider text-white/45 block mb-2.5">
                  Rarity Tier (Changes VFX, Gem &amp; Card)
                </span>
                <div className="grid grid-cols-5 gap-1.5">
                  {RARITY_TIERS.map((tier) => {
                    const active = rarity === tier.id;
                    return (
                      <button
                        key={tier.id}
                        onClick={() => handleSelectRarity(tier)}
                        className={`py-2 px-1 rounded-xl border text-[10px] font-mono font-semibold transition-all flex flex-col items-center gap-1.5 ${
                          active
                            ? 'bg-white/10 border-white/40 text-white'
                            : 'bg-white/[0.02] border-white/10 text-white/50 hover:text-white'
                        }`}
                      >
                        <span className="w-3 h-3 rounded-full" style={{ backgroundColor: tier.color }} />
                        <span>{tier.label}</span>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* 3D Chest Material Finish Preset */}
              <div className="pt-2 border-t border-white/10">
                <span className="text-[10px] font-mono uppercase tracking-wider text-white/45 block mb-2.5">
                  3D PBR Material Finish
                </span>
                <div className="grid grid-cols-3 gap-2">
                  {MATERIAL_PRESETS.map((mat) => {
                    const active = materialPreset === mat.id;
                    return (
                      <button
                        key={mat.id}
                        onClick={() => {
                          setMaterialPreset(mat.id);
                          syncRive({ materialPreset: mat.id });
                        }}
                        className={`p-2.5 rounded-xl border text-left transition-all ${
                          active
                            ? 'bg-white/10 border-white/40 text-white'
                            : 'bg-white/[0.02] border-white/10 text-white/55 hover:text-white'
                        }`}
                      >
                        <div className="flex items-center gap-1.5 mb-1">
                          <span className="w-2.5 h-2.5 rounded-full border border-white/25" style={{ backgroundColor: mat.primary }} />
                          <span className="w-2.5 h-2.5 rounded-full border border-white/25" style={{ backgroundColor: mat.accent }} />
                        </div>
                        <p className="text-[11px] font-semibold leading-tight">{mat.label}</p>
                        <p className="text-[9.5px] font-mono text-white/45 mt-0.5">{mat.sub}</p>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Custom Reward Name & Stat */}
              <div className="pt-2 border-t border-white/10 space-y-3">
                <span className="text-[10px] font-mono uppercase tracking-wider text-white/45 flex items-center gap-1.5">
                  <Layers className="w-3.5 h-3.5" />
                  Live Card Data-Binding
                </span>

                <div>
                  <label className="text-[11px] text-white/60 block mb-1">Reward Title</label>
                  <input
                    type="text"
                    maxLength={18}
                    value={rewardName}
                    onChange={(e) => {
                      const val = e.target.value.toUpperCase();
                      setRewardName(val);
                      syncRive({ rewardName: val });
                    }}
                    className="w-full px-3 py-2 rounded-xl bg-black/50 border border-white/15 text-xs font-mono text-white focus:outline-none focus:border-white/40"
                  />
                </div>

                <div>
                  <label className="text-[11px] text-white/60 block mb-1">Stat Bonus Line</label>
                  <input
                    type="text"
                    maxLength={28}
                    value={rewardStat}
                    onChange={(e) => {
                      const val = e.target.value;
                      setRewardStat(val);
                      syncRive({ rewardStat: val });
                    }}
                    className="w-full px-3 py-2 rounded-xl bg-black/50 border border-white/15 text-xs font-mono text-white focus:outline-none focus:border-white/40"
                  />
                </div>
              </div>

              {/* Unity C# Snippet */}
              <div className="pt-4 border-t border-white/10">
                <div className="flex items-center justify-between mb-2">
                  <span className="text-[10px] font-mono uppercase tracking-wider text-white/50 flex items-center gap-1.5">
                    <Code2 className="w-3.5 h-3.5 text-rose-400" />
                    Unity C# Reward Hook
                  </span>
                  <button
                    onClick={handleCopyUnity}
                    className="text-[11px] font-mono text-white/75 hover:text-white flex items-center gap-1"
                  >
                    {copiedUnity ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                    {copiedUnity ? 'Copied!' : 'Copy C#'}
                  </button>
                </div>
                <pre className="p-3.5 rounded-xl bg-[#07090E] border border-white/10 text-[10.5px] leading-relaxed font-mono text-white/75 overflow-x-auto custom-scrollbar">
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
